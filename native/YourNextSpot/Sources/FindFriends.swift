import SwiftUI
import Contacts
import CryptoKit
import MessageUI

// MARK: - Find friends from your contacts
// The phone hashes every email address in your contacts (SHA-256, lowercased) and asks the server which
// hashes belong to people on Chili. Names, numbers and addresses never leave the phone.

struct ContactMatch: Decodable, Identifiable {
    let id: String
    let name: String
    var avatarVersion: Int64?
    let emailHash: String?
    var status: String   // none | requested | incoming | friends
    var friend: Friend { Friend(id: id, name: name, avatarVersion: avatarVersion) }
}

struct PhoneContact: Identifiable, Hashable {
    let id: String
    let name: String
    let phone: String?
    let emailHashes: [String]
    var phoneHashes: [String] = []
    var hashes: [String] { emailHashes + phoneHashes }
}

@MainActor
final class FindFriendsModel: ObservableObject {
    enum State { case idle, explain, asking, denied, loading, failed, ready }
    @Published var state: State = .idle
    @Published var onChili: [(contact: String, match: ContactMatch)] = []
    @Published var others: [PhoneContact] = []
    /// iOS 18 "limited" access: Chili sees only the contacts you picked, so most friends can't be found.
    @Published var limited = false

    nonisolated static func hash(_ email: String) -> String {
        SHA256.hash(data: Data(email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// `allowed` is a tap on "Find my friends": before that, say what happens before iOS asks.
    func start(allowed: Bool = false) async {
        if state == .loading || state == .asking { return }   // a second tap while it's already looking
        #if APPCLIP
        state = .denied; return
        #else
        let status = CNContactStore.authorizationStatus(for: .contacts)
        if status == .denied || status == .restricted { state = .denied; return }
        if status == .notDetermined && !allowed { state = .explain; return }
        if status == .notDetermined {
            state = .asking
            let ok = (try? await CNContactStore().requestAccess(for: .contacts)) ?? false
            if !ok { state = .denied; return }
        }
        limited = CNContactStore.authorizationStatus(for: .contacts) == .limited
        state = .loading
        let cc = PhoneNumbers.homeCode
        let contacts = await Task.detached(priority: .userInitiated) { () -> [PhoneContact] in
            let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactEmailAddressesKey, CNContactPhoneNumbersKey] as [CNKeyDescriptor]
            var out: [PhoneContact] = []
            try? CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { c, _ in
                let name = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                guard !name.isEmpty else { return }
                out.append(PhoneContact(id: c.identifier, name: name,
                                        phone: c.phoneNumbers.first?.value.stringValue,
                                        emailHashes: c.emailAddresses.map { FindFriendsModel.hash($0.value as String) },
                                        phoneHashes: c.phoneNumbers.flatMap { PhoneNumbers.readings($0.value.stringValue, defaultCode: cc).map(PhoneNumbers.hash) }))
            }
            return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }.value

        // The server takes 3,000 at a time. In the order of the list, up to three goes: picked at random, a friend could be
        // found one day and not the next.
        var seen = Set<String>()
        let hashes = Array(contacts.flatMap(\.hashes).filter { seen.insert($0).inserted }.prefix(9000))
        struct Body: Encodable { let hashes: [String] }
        struct R: Decodable { let people: [ContactMatch] }
        var people: [ContactMatch] = [], answered = false
        for start in stride(from: 0, to: hashes.count, by: 3000) {
            guard let r: R = try? await API.call("POST", "/friends/match", body: Body(hashes: Array(hashes[start..<min(start + 3000, hashes.count)]))) else { break }
            answered = true
            people += r.people.filter { new in !people.contains { $0.id == new.id } }
        }
        if !answered && !hashes.isEmpty { state = .failed; return }
        var matched = Set<String>()
        onChili = people.compactMap { m in
            guard let c = contacts.first(where: { $0.hashes.contains(m.emailHash ?? "") }) else { return (m.name, m) }
            matched.insert(c.id)
            return (c.name, m)
        }
        others = contacts.filter { !matched.contains($0.id) && $0.phone != nil }
        state = .ready
        #endif
    }

    func cancelled(_ m: ContactMatch) {
        if let i = onChili.firstIndex(where: { $0.match.id == m.id }) { onChili[i].match.status = "none" }
    }

    func add(_ m: ContactMatch) async {
        struct R: Decodable { let status: String }
        guard let i = onChili.firstIndex(where: { $0.match.id == m.id }) else { return }
        let before = onChili[i].match.status
        onChili[i].match.status = "requested"
        let sent = await Store.shared.saving {
            let r: R = try await API.call("POST", Follows.on && before != "incoming" ? "/follow/\(m.id)" : "/friends/\(m.id)/request", body: [String: String]())
            // Look it up again: the list may have changed while the request was out.
            if let j = self.onChili.firstIndex(where: { $0.match.id == m.id }) { self.onChili[j].match.status = r.status }
            if r.status == "requested" { Push.askForFriends() }
            await Store.shared.pullFriends()
        }
        // It didn't go through: don't claim it did (Retry on the toast sends it again).
        if !sent, let j = onChili.firstIndex(where: { $0.match.id == m.id }) { onChili[j].match.status = before }
    }
}

struct FindFriendsView: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = FindFriendsModel()
    @State private var search = ""
    @State private var texting: PhoneContact?

    private var inviteText: String {
        String(localized: "Add me on Chili, where I keep my best restaurants, cafés and bars. \(session.user?.inviteUrl ?? "")")
    }

    var body: some View {
        NavigationStack {
            Group {
                switch model.state {
                case .explain:
                    VStack(alignment: .leading, spacing: 16) {
                        Poster(line: String(localized: "Who's already on Chili?"))
                        Text("Chili checks your contacts against people on Chili. Your phone scrambles each number and email before anything is sent, and names never leave your phone.")
                            .font(Typo.body).foregroundStyle(Ember.ink2)
                        PrimaryButton(title: String(localized: "Find my friends"), icon: "person.2.fill") { Task { await model.start(allowed: true) } }
                        InviteShareLink { Text("Send your invite link instead").font(Typo.headline).foregroundStyle(Ember.link).frame(maxWidth: .infinity, minHeight: 44) }
                    }
                    .padding(Theme.margin)
                    .frame(maxHeight: .infinity, alignment: .top)
                case .failed:
                    VStack(spacing: 16) {
                        Image(systemName: "wifi.exclamationmark").scaledFont(34, cap: 1.35).foregroundStyle(Ember.ink2)
                        Text("Couldn't reach Chili").font(Typo.headline)
                        Text("Check your connection and try again.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                        Button("Try again") { Task { await model.start(allowed: true) } }
                            .font(Typo.headline).foregroundStyle(Ember.link).frame(minHeight: 44)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .idle, .asking, .loading:
                    VStack(spacing: 16) {
                        ProgressView()
                        Text("Looking through your contacts…").font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .denied:
                    VStack(alignment: .leading, spacing: 16) {
                        Poster(line: String(localized: "Chili can't see your contacts."))
                        Text("Turn on Contacts for Chili in Settings to find friends who are already here. Or send your invite link instead.")
                            .font(Typo.body).foregroundStyle(Ember.ink2)
                        PrimaryButton(title: String(localized: "Open Settings"), icon: "gear") {
                            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                        }
                        InviteShareLink { Text("Send your invite link").font(Typo.headline).foregroundStyle(Ember.link).frame(maxWidth: .infinity, minHeight: 44) }
                    }
                    .padding(Theme.margin)
                    .frame(maxHeight: .infinity, alignment: .top)
                case .ready:
                    list
                }
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("Find friends")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .task { if model.state == .idle { await model.start() } }
            // Back from Settings with more access: look again.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                let s = CNContactStore.authorizationStatus(for: .contacts)
                if (model.state == .denied && s != .denied) || (model.limited && s == .authorized) {
                    model.state = .idle
                    Task { await model.start(allowed: true) }
                }
            }
            .sheet(item: $texting) { c in
                MessageComposer(recipient: c.phone ?? "", body: inviteText).ignoresSafeArea()
            }
        }
        .sessionErrors()
    }

    private var list: some View {
        let q = search.trimmingCharacters(in: .whitespaces)
        let others = q.isEmpty ? model.others : model.others.filter { $0.name.localizedCaseInsensitiveContains(q) }
        return List {
            if model.limited {
                Section {
                    Text("Chili can only see the few contacts you picked, so it can't find most of your friends. Give it full access in Settings, then come back.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink)
                    Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                        .font(Typo.headline).foregroundStyle(Ember.link)
                }
                .listRowBackground(Theme.card)
            }
            Section {
                if model.onChili.isEmpty {
                    Text("None of your contacts are on Chili yet. Be the first: invite a few below.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                if model.onChili.count < 3 {
                    Text("Friends show up here when the email they joined Chili with is in your contacts. If someone's missing, send them your link: one tap and you're friends.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                ForEach(model.onChili, id: \.match.id) { item in
                    HStack(spacing: 12) {
                        Avatar(friend: item.match.friend, size: 40)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.contact).font(Typo.headline).foregroundStyle(Ember.ink)
                            if item.contact != item.match.name { Text("\(item.match.name) on Chili").font(Typo.secondary).foregroundStyle(Ember.ink2) }
                        }
                        Spacer()
                        statusButton(item.match)
                    }
                    .listRowBackground(Theme.card)
                }
            } header: {
                Text(model.onChili.isEmpty ? "On Chili" : "On Chili, \(model.onChili.count)").kicker().textCase(nil)
            } footer: {
                Text("Found by phone number (for people who turned on \"Let friends find me by phone\") and email address. Not here? Send them your friend code.")
            }

            if !model.others.isEmpty {
                Section {
                    if others.isEmpty { Text("No matches.").font(Typo.secondary).foregroundStyle(Ember.ink2).listRowBackground(Theme.card) }
                    ForEach(others.prefix(300)) { c in
                        HStack {
                            Text(c.name).font(Typo.body).foregroundStyle(Ember.ink)
                            Spacer()
                            Button("Invite") {
                                if MFMessageComposeViewController.canSendText() { texting = c }
                                else if let p = c.phone, let u = URL(string: "sms:\(p.filter { $0.isNumber || $0 == "+" })") { UIApplication.shared.open(u) }
                            }
                            .buttonStyle(CreamButtonStyle(height: 44))
                        }
                        .listRowBackground(Theme.card)
                    }
                } header: { Text("Invite by text").kicker().textCase(nil) }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(24)
        .listRowSeparatorTint(Ember.line)
        .scrollContentBackground(.hidden)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search contacts")
    }

    @ViewBuilder private func statusButton(_ m: ContactMatch) -> some View {
        switch m.status {
        case "friends":
            Label("Friends", systemImage: "checkmark").scaledFont(15, .semibold).foregroundStyle(Ember.ink2)
        case "following":
            Label("Following", systemImage: "checkmark").scaledFont(15, .semibold).foregroundStyle(Ember.ink2)
        case "requested":
            RequestedButton(friend: m.friend) { model.cancelled(m) }
        default:
            Button(m.status == "incoming" ? "Accept" : Follows.on ? "Follow" : "Add") { Task { await model.add(m) } }
                .scaledFont(15, .semibold).foregroundStyle(Theme.onPrimary)
                .padding(.horizontal, 16).padding(.vertical, 8).emberFill(Capsule())
                .buttonStyle(.plain)
        }
    }
}

/// The system Messages sheet, filled in.
struct MessageComposer: UIViewControllerRepresentable {
    let recipient: String
    let body: String
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: { dismiss() }) }
    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let vc = MFMessageComposeViewController()
        vc.recipients = [recipient]
        vc.body = body
        vc.messageComposeDelegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let dismiss: () -> Void
        init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }
        func messageComposeViewController(_ c: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) { dismiss() }
    }
}
