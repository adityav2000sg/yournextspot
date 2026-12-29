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
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    /// Contacts as (full name to show, first name to keep): only first names are saved with visits.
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
        // A typed "Anousha" is your friend Anousha: she's listed once, up in Friends, not again down here.
        var counts: [String: Int] = [:]
        for v in store.visits { for n in v.with where store.friend(named: n) == nil { counts[n, default: 0] += 1 } }
        return counts.keys.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : $0 < $1 }.filter(matches)
    }

    private var fromContacts: [(full: String, first: String)] {
        let known = Set(store.friends.map(\.name) + past)
        return contacts.filter { !known.contains($0.first) && store.friend(named: $0.full) == nil && matches($0.full) }
    }

    private var typed: String? {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return nil }
        let all = store.friends.map(\.name) + past + contacts.map(\.first) + selected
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
                    }
                }
                if let typed {
                    Section {
                        Button { toggle(typed); query = "" } label: {
                            Label("Add \(typed)", systemImage: "plus.circle.fill").foregroundStyle(Ember.link)
                        }
                    }
                }
                section(String(localized: "Chili friends"), friends, faces: true)
                section(String(localized: "People you've been out with"), past)
                if canReadContacts {
                    let list = fromContacts
                    if !list.isEmpty {
                        Section {
                            ForEach(list, id: \.full) { c in
                                Button { toggle(c.first) } label: {
                                    HStack {
                                        Text(c.full).foregroundStyle(Ember.ink)
                                        Spacer()
                                        Image(systemName: selected.contains(c.first) ? "checkmark.circle.fill" : "circle")
                                            .scaledFont(20, .semibold, cap: 1.35)
                                            .foregroundStyle(selected.contains(c.first) ? Ember.ember : Ember.ink3)
                                    }
                                    .frame(minHeight: 44).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .listRowBackground(Theme.card)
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
                    } footer: { Text("Names stay on your phone. Only the first name is saved with the visit.") }
                } else {
                    Section {
                        Button { ContactsPresenter.pick { names in for n in names where !selected.contains(n) { selected.append(n) } } } label: {
                            Label("Choose from Contacts", systemImage: "person.crop.circle.badge.plus").foregroundStyle(Ember.link)
                        }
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
        if let i = selected.firstIndex(of: n) { selected.remove(at: i) } else { selected.append(n) }
        if let ids = friendIds, let f = store.friends.first(where: { $0.name == n }) {
            if selected.contains(n) { if !ids.wrappedValue.contains(f.id) { ids.wrappedValue.append(f.id) } }
            else { ids.wrappedValue.removeAll { $0 == f.id } }
        }
    }

    /// Given and family name, sorted. Read on the phone only; nothing leaves it, and only the first name is kept.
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

/// Apple's contact picker, presented the UIKit way (full screen, with its own search), not wrapped in a sheet.
@MainActor
enum ContactsPresenter {
    private static var delegate: Delegate?

    static func pick(_ done: @escaping ([String]) -> Void) {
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
        let done: ([String]) -> Void
        init(done: @escaping ([String]) -> Void) { self.done = done }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contacts: [CNContact]) {
            done(contacts.map { $0.givenName.isEmpty ? $0.familyName : $0.givenName }.filter { !$0.isEmpty })
        }
    }
}
