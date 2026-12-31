import SwiftUI
import Contacts
import ContactsUI

/// "Who was there?": search everyone you might have been out with, in one list. Chili friends first, then people
/// from your past visits (most often first), then your contacts when Chili may already read them. Anyone else can
/// be added by typing their name. Without Contacts access, Apple's own picker opens (with its own search).
struct WhoWasThereSheet: View {
    @Binding var selected: [String]
    /// The Chili friends picked, by id, so they can be tagged. Names typed or from Contacts stay names.
    var friendIds: Binding<[String]>? = nil
    /// Makes a link to this visit for anyone here who isn't a friend yet. Nil: no links from here (a visit that's just yours).
    var invite: GuestInvite? = nil
    /// Already on the shared visit, so there's nobody to invite.
    var onVisit: (String) -> Bool = { _ in false }
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    /// Contacts as (whole name to show, first name to keep).
    @State private var contacts: [(full: String, first: String)] = []
    @FocusState private var searching: Bool

    @State private var access = CNContactStore.authorizationStatus(for: .contacts)
    /// Full access, or the contacts you chose to share (iOS 18's limited access): either way, they're searchable here.
    private var canReadContacts: Bool { access == .authorized || access == .limited }

    private func matches(_ name: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || name.localizedCaseInsensitiveContains(q)
    }

    private var friends: [String] { store.friends.map(\.name).filter(matches) }

    /// Names from your own visits, most frequent first (not already a friend).
    private var past: [String] {
        everyone.filter { n in
            // On this visit as "Ana L", Ana Lim is already here: her row would add her a second time.
            matches(n) && (selected.contains(n) || Self.name(for: n, in: others(selected), beside: everyone) == nil)
        }
    }

    private var everyone: [String] {
        // A typed "Anousha" is your friend Anousha: she's listed once, up in Friends, not again down here.
        var counts: [String: Int] = [:]
        for v in store.visits { for n in v.with where store.friend(named: n) == nil { counts[n, default: 0] += 1 } }
        return counts.keys.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : $0 < $1 }
    }

    private var fromContacts: [(full: String, first: String)] {
        let past = past, all = contacts.map(\.full)
        return contacts.filter { c in
            guard matches(c.full), store.friend(named: c.full) == nil else { return false }
            // Listed above already, whole or as the first name they were kept under.
            return Self.name(for: c.full, in: past, beside: all, first: true) == nil
        }
    }

    /// Contacts picked, by whole name, and the name each was kept under. Outlives the sheet: opened again, it still
    /// knows which Ben is the one on the visit.
    private static var remembered: [String: String] = [:]
    @State private var picked: [String: String] = Self.remembered

    private func others(_ names: [String]) -> [String] { names.filter { n in !store.friends.contains { $0.name == n } } }

    /// The one of `names` that is this person, whole or shortened ("Ana L" for Ana Lim). Nothing when the short name
    /// fits somebody else in `beside` too. A first name alone only counts with `first`.
    nonisolated static func name(for full: String, in names: [String], beside: [String], first: Bool = false) -> String? {
        // By first letter to begin with: this runs for every contact at each letter typed.
        let letter = full.prefix(1).lowercased()
        let names = names.filter { $0.prefix(1).lowercased() == letter }
        if names.isEmpty { return nil }
        if let n = names.first(where: { $0.caseInsensitiveCompare(full) == .orderedSame }) { return n }
        let size = full.split(separator: " ").count
        return names.first { n in
            let words = n.split(separator: " ").count
            guard words <= size, words > 1 || first, PastVisits.sameName(n, full) else { return false }
            // Somebody known by less than that ("Ben" beside "Ben K") doesn't make it unclear who it is.
            return !beside.contains { $0.split(separator: " ").count >= words && $0.caseInsensitiveCompare(full) != .orderedSame && $0.caseInsensitiveCompare(n) != .orderedSame && PastVisits.sameName(n, $0) }
        }
    }

    /// The name this contact is on the visit under, if they're on it.
    private func onVisit(_ c: (full: String, first: String)) -> String? {
        if let n = picked[c.full], selected.contains(n) { return n }
        let free = others(selected).filter { n in !picked.contains { $0.key != c.full && $0.value == n } }
        // Without the list of contacts there's no telling whether "Ben" is this Ben, so picking one adds them.
        return Self.name(for: c.full, in: free, beside: contacts.map(\.full), first: !contacts.isEmpty)
    }

    /// The first name, and as much of the surname as it takes when a friend, or somebody already picked, has that first
    /// name too: Ana Lim kept as "Ana" became your friend Ana Wee.
    private func kept(_ c: (full: String, first: String)) -> String {
        let taken = { (n: String) in store.friend(named: n) != nil || selected.contains { PastVisits.sameName(n, $0) }
            || store.friends.contains { PastVisits.sameName(n, $0.name) } }
        // Out with you before: the same name again, so one person stays one.
        if let n = Self.name(for: c.full, in: everyone, beside: contacts.map(\.full)), !selected.contains(n) { return n }
        // Another of your contacts it would fit just as well: opened again after a restart, it couldn't tell which one is on the
        // visit, listed them as not on it, and they went on twice.
        let shared = { (n: String) in contacts.contains { $0.full != c.full && $0.full.contains(" ") && PastVisits.sameName(n, $0.full) } }
        guard taken(c.first) || shared(c.first), c.full.count > c.first.count else { return c.first }
        let rest = c.full.dropFirst(c.first.count + 1)
        // An initial, or the whole surname: Ana Lee beside Ana Lim was "Ana Le", which is another surname.
        let short = c.first + " " + String(rest.prefix(1))
        return taken(short) || shared(short) ? c.full : short
    }

    private func isPicked(_ c: (full: String, first: String)) -> Bool { onVisit(c) != nil }

    private func toggle(contact c: (full: String, first: String)) {
        if let n = onVisit(c) {
            selected.removeAll { $0 == n }
            picked[c.full] = nil
        } else {
            let n = kept(c)
            picked = picked.filter { $0.value != n }
            picked[c.full] = n
            if !selected.contains(n) { selected.append(n) }
        }
        Self.remembered = picked
    }

    /// Picked, but not a friend: the ones a link is for.
    private var strangers: [String] { store.guestNames(selected, tagged: friendIds?.wrappedValue ?? []).filter { !onVisit($0) } }

    private var typed: String? {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return nil }
        // Already on it, or a first name two friends share: they're listed right below, whole.
        func means(_ name: String) -> Bool { PastVisits.sameName(q, name) && q.count <= name.count }
        if selected.contains(where: means) || (store.friend(named: q) == nil && store.friends.contains { means($0.name) }) { return nil }
        let all = store.friends.map(\.name) + past + contacts.map(\.full) + selected
        return all.contains { $0.caseInsensitiveCompare(q) == .orderedSame } ? nil : q
    }

    var body: some View {
        NavigationStack {
            List {
                if !selected.isEmpty {
                    Section {
                        FlowLayout(spacing: 8) {
                            ForEach(selected, id: \.self) { n in
                                Button { selected.removeAll { $0 == n } } label: {
                                    HStack(spacing: 4) {
                                        Text(n).font(Typo.secondary.weight(.medium))
                                        Image(systemName: "xmark").scaledFont(10, .bold, cap: 1.35)
                                    }
                                    .foregroundStyle(Ember.link)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .glass(Capsule(), shadow: false)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(n)")
                            }
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(Theme.card)
                    }
                }
                if let invite, !strangers.isEmpty {
                    Section {
                        ForEach(strangers, id: \.self) { n in
                            GuestSendRow(name: n, invite: invite).listRowBackground(Theme.card)
                        }
                    } header: { Text("Not in your friends yet").kicker().textCase(nil) } footer: { Text("The link adds them to this visit.") }
                }
                if let typed {
                    Section {
                        // A friend's first name adds that friend, and says so.
                        let name = store.friend(named: typed)?.name ?? typed
                        Button { add(name); query = "" } label: {
                            Label("Add \(name)", systemImage: "plus.circle.fill").foregroundStyle(Ember.link)
                        }
                        .listRowBackground(Theme.card)
                    }
                }
                section(String(localized: "Chili friends"), friends, faces: true)
                section(String(localized: "People you've been out with"), past)
                if canReadContacts {
                    let list = fromContacts
                    if !list.isEmpty {
                        Section {
                            ForEach(list, id: \.full) { c in
                                let on = isPicked(c)
                                Button { toggle(contact: c) } label: {
                                    HStack {
                                        Text(c.full).foregroundStyle(Ember.ink)
                                        Spacer()
                                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                            .scaledFont(20, .semibold, cap: 1.35)
                                            .foregroundStyle(on ? Ember.ember : Ember.ink3)
                                    }
                                    .frame(minHeight: 44).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .listRowBackground(Theme.card)
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        } header: { Text("Contacts").kicker().textCase(nil) }
                    }
                } else if access == .notDetermined {
                    Section {
                        Button {
                            Task {
                                _ = try? await CNContactStore().requestAccess(for: .contacts)
                                access = CNContactStore.authorizationStatus(for: .contacts)
                                if canReadContacts { contacts = await Self.loadContacts() }
                            }
                        } label: {
                            Label("Search your contacts here", systemImage: "magnifyingglass").foregroundStyle(Ember.link)
                        }
                        .listRowBackground(Theme.card)
                    } footer: { Text("Names stay on your phone. The visit keeps the first name, and an initial if it needs one.") }
                } else {
                    Section {
                        Button { ContactsPresenter.pick { people in
                            for c in people {
                                if let f = store.friend(named: c.full) { add(f.name) } else if !isPicked(c) { toggle(contact: c) }
                            }
                        } } label: {
                            Label("Choose from Contacts", systemImage: "person.crop.circle.badge.plus").foregroundStyle(Ember.link)
                        }
                        .listRowBackground(Theme.card)
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search names")
            .searchFocused($searching)
            .listStyle(.insetGrouped)
            .listSectionSpacing(24)
            .listRowSeparatorTint(Ember.line)
            .scrollContentBackground(.hidden).background(Theme.ground)
            .navigationTitle("Who was there?")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .task {
                searching = true
                if canReadContacts { contacts = await Self.loadContacts() }
            }
        }
    }

    /// Ember rows: a face for Chili friends, the name, and a filled ember tick when they're in.
    @ViewBuilder private func section(_ title: String, _ names: [String], faces: Bool = false) -> some View {
        if !names.isEmpty {
            Section {
                ForEach(names, id: \.self) { n in
                    let on = selected.contains(n)
                    Button { withAnimation(Weight.settle) { toggle(n) } } label: {
                        HStack(spacing: 12) {
                            if faces, let f = store.friends.first(where: { $0.name == n }) { Avatar(friend: f, size: 36) }
                            Text(n).font(.system(.body, weight: on ? .semibold : .regular)).foregroundStyle(Ember.ink)
                            Spacer()
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .scaledFont(20, .semibold, cap: 1.35)
                                .foregroundStyle(on ? Ember.ember : Ember.ink3)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Theme.card)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            } header: { Text(title).kicker().textCase(nil) }
        }
    }

    private func toggle(_ raw: String) {
        // A friend picked by first name (from past visits or Contacts) is that friend: full name, tagged by id.
        let n = store.friend(named: raw)?.name ?? raw
        guard let i = selected.firstIndex(of: n) else { add(n); return }
        selected.remove(at: i)
        if let ids = friendIds, let f = store.friends.first(where: { $0.name == n }) { ids.wrappedValue.removeAll { $0 == f.id } }
    }

    /// Only ever adds: somebody already there stays.
    private func add(_ name: String) {
        if !selected.contains(name) { selected.append(name) }
        if let ids = friendIds, let f = store.friends.first(where: { $0.name == name }), !ids.wrappedValue.contains(f.id) { ids.wrappedValue.append(f.id) }
    }

    /// Given and family name, sorted. Read on the phone only; of the ones you pick, `kept` is what stays.
    static func loadContacts() async -> [(full: String, first: String)] {
        await Task.detached(priority: .userInitiated) {
            var out: [String: String] = [:]
            let keys = [CNContactGivenNameKey, CNContactFamilyNameKey] as [CNKeyDescriptor]
            try? CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { c, _ in
                let full = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                if !full.isEmpty { out[full] = c.givenName.isEmpty ? c.familyName : c.givenName }
            }
            return out.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }.map { ($0, out[$0]!) }
        }.value
    }
}

/// Somebody who isn't in your friends yet, with their link one tap away.
private struct GuestSendRow: View {
    let name: String
    let invite: GuestInvite
    @State private var busy = false

    var body: some View {
        HStack(spacing: 12) {
            Avatar(friend: Friend(id: "contact-" + name, name: name), size: 36).accessibilityHidden(true)
            Text(name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).frame(maxWidth: .infinity, alignment: .leading)
            Button { send() } label: {
                HStack(spacing: 8) {
                    if busy { ProgressView().controlSize(.small) } else { Image(systemName: "paperplane.fill") }
                    Text("Send link")
                }
            }
            .buttonStyle(CreamButtonStyle(height: 44))
            .lineLimit(1).fixedSize()
            .disabled(busy)
            .accessibilityLabel("Send \(name) a link")
        }
        .padding(.vertical, 4)
    }

    private func send() {
        guard !busy else { return }
        busy = true
        Task {
            let r = await OutingStore.shared.guestLink(visitID: invite.visitID, name: name, place: invite.place)
            busy = false
            if let e = r.error { Store.shared.fail(e); return }
            invite.onMade(name)
            RichShare.present(image: nil, url: r.url, text: r.text ?? "", title: String(localized: "Add your rating on Chili"))
        }
    }
}

/// Apple's contact picker, presented the UIKit way (full screen, with its own search), not wrapped in a sheet.
@MainActor
enum ContactsPresenter {
    private static var delegate: Delegate?

    static func pick(_ done: @escaping ([(full: String, first: String)]) -> Void) {
        guard let top = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return }
        var vc = top
        while let p = vc.presentedViewController { vc = p }
        let picker = CNContactPickerViewController()
        let d = Delegate(done: done)
        delegate = d
        picker.delegate = d
        picker.anchorPopover(in: vc.view)   // iPad: if it shows as a popover, it needs somewhere to sit
        vc.present(picker, animated: true)
    }

    final class Delegate: NSObject, CNContactPickerDelegate {
        let done: ([(full: String, first: String)]) -> Void
        init(done: @escaping ([(full: String, first: String)]) -> Void) { self.done = done }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contacts: [CNContact]) {
            done(contacts.map { c in
                (full: [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " "), first: c.givenName.isEmpty ? c.familyName : c.givenName)
            }.filter { !$0.first.isEmpty })
        }
    }
}
