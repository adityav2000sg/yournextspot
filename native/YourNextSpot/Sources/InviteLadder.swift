import SwiftUI
import Contacts
import ContactsUI
import MessageUI

// MARK: - The invite ladder: 1 friend = a Host seal, 3 = Ember and Saffron, 10 = the Scoville card finish
//
// Counted by the server (`invitedCount` on /me: people who joined through you). Nothing in Chili ever waits on
// it: the rewards are extras, never a gate (App Review 3.2.2). A reward once earned stays, even if the count drops.

enum InviteLadder {
    static let seal = 1, colours = 3, scoville = 10
    private static let bestKey = "ladder.best"

    /// People who joined through you, never less than the most we've seen. -invited N for screenshots.
    @MainActor static var count: Int {
        #if DEBUG
        if let n = Launch.value("-invited").flatMap(Int.init) { return n }
        #endif
        let now = Session.shared.user?.invitedCount ?? 0
        let best = UserDefaults.standard.integer(forKey: bestKey)
        if now > best { UserDefaults.standard.set(now, forKey: bestKey) }
        return max(now, best)
    }
    /// Every perk without inviting anyone: Chili's founder, and the people with First Edition.
    @MainActor static var isFounder: Bool { Session.shared.user?.founder == true || CardWear.hasFirst }
    @MainActor static var hasSeal: Bool { isFounder || count >= seal }
    @MainActor static var hasScoville: Bool { isFounder || count >= scoville }

    /// The card finish you picked: "scoville", or "" for your eating type's own.
    static let finishKey = "card.finish"
    /// The Scoville finish is on the card: unlocked and chosen.
    @MainActor static var scovilleOn: Bool { hasScoville && UserDefaults.standard.string(forKey: finishKey) == "scoville" }

    /// The words that go with the link, everywhere an invite is sent from the ladder.
    static func message(_ link: String) -> String {
        String(localized: "Come eat with me on Chili. It's where I keep my best restaurants, cafés and bars. \(link)")
    }
    /// Your invite link (it makes whoever opens it your friend), else the App Store.
    @MainActor static var link: String {
        Session.shared.user?.inviteUrl ?? ShareLinks.appStore(.invite).absoluteString
    }
}

extension CardFinish {
    /// Scoville: deep chili red, with the C going from red to ember.
    static let scoville = CardFinish(top: Color(uiColor: UIColor(hex: 0x8A0C12)), base: Color(uiColor: UIColor(hex: 0x3A040A)),
                                     glow: Color(uiColor: UIColor(hex: 0xFF7A2A)), ink: Color(uiColor: UIColor(hex: 0xFFF3E8)),
                                     sub: Color(uiColor: UIColor(hex: 0xF2A88E)))
}

/// The three rungs as rows: done, or how many to go. Shared by Friends and the onboarding step.
struct LadderRows: View {
    var count: Int
    /// Ember and Saffron are also yours from three friends on Chili (the reward before the ladder): never taken back.
    var coloursGot = false
    /// In Friends: "Try" on the colours and "See it" on the finish once they're yours. Onboarding just shows them.
    var actions = true
    var tryColours: () -> Void = {}
    @State private var picking = false

    var body: some View {
        VStack(spacing: 0) {
            row(InviteLadder.seal, icon: "seal", title: String(localized: "Host seal"),
                text: count >= InviteLadder.seal || InviteLadder.isFounder ? String(localized: "It's by your name on your Chili card.")
                                                                               : String(localized: "By your name on your Chili card, once someone you invited joins.")) {
                if actions { Button("See it") { AppRouter.shared.tab = "passport" }.buttonStyle(.textLink).frame(minWidth: 44, minHeight: 44, alignment: .trailing) }
            }
            Hairline()
            row(InviteLadder.colours, icon: "paintpalette", title: String(localized: "Ember and Saffron"), text: String(localized: "Two share card colours, yours for good.")) {
                if actions { Button("Try") { tryColours() }.buttonStyle(.textLink).frame(minWidth: 44, minHeight: 44, alignment: .trailing) }
            }
            Hairline()
            row(InviteLadder.scoville, icon: "flame", title: String(localized: "Scoville finish"), text: String(localized: "A deep chili card, for bringing ten.")) {
                #if !APPCLIP
                // Chili's founder wears it already. Anyone who earned it puts it on where every finish is picked.
                if actions, Session.shared.user?.founder != true {
                    Button("See it") { picking = true }.buttonStyle(.textLink).frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                }
                #endif
            }
        }
        #if !APPCLIP
        .sheet(isPresented: $picking) { FinishPicker() }
        #endif
    }

    private func row<T: View>(_ goal: Int, icon: String, title: String, text: String, @ViewBuilder done: () -> T) -> some View {
        let got = InviteLadder.isFounder || count >= goal || (goal == InviteLadder.colours && coloursGot)
        return HStack(spacing: 16) {
            ZStack {
                Circle().fill(got ? AnyShapeStyle(Ember.yes) : AnyShapeStyle(Ember.wash))
                Image(systemName: got ? icon + ".fill" : icon).font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(got ? .white : Ember.ink2)
            }
            .frame(width: 40, height: 40)
            .overlay(alignment: .bottomTrailing) {
                // Earned: said by the tick, not by the colour alone.
                if got {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .black)).foregroundStyle(Theme.inkOnLight)   // design-ok: fits its badge
                        .frame(width: 18, height: 18).background(Ember.paper, in: Circle())
                        .shadow(color: Ember.shadow.opacity(0.2), radius: 2, y: 1)
                        .offset(x: 4, y: 4)
                }
            }
            .accessibilityElement().accessibilityLabel(got ? "Earned" : "Locked")
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    Text(title).font(.headline).foregroundStyle(got ? Ember.ink : Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if got { done().padding(.vertical, -12) } else {
                        HStack(spacing: 4) {
                            Image(systemName: "lock.fill").font(.caption2)
                            Text("\(goal - count) to go").font(.subheadline.weight(.semibold).monospacedDigit())
                        }
                        .foregroundStyle(Ember.ink2)
                        .fixedSize()
                    }
                }
                Text(text).font(.subheadline).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 12)
        // The rows' buttons and switch stay reachable: combining would hide them behind one element.
        .accessibilityElement(children: got && actions ? .contain : .combine)
    }
}

/// Who joined Chili through you: how many, and the ones who are your friends, newest first. Anyone else is only counted.
struct InvitedPeople: Decodable, Equatable {
    let count: Int
    let people: [Friend]

    /// Nil from an older server, or with no connection: the card then says only how many.
    @MainActor static func load() async -> InvitedPeople? {
        if AppConfig.demo { return InvitedPeople(count: InviteLadder.count, people: Array(Store.shared.friends.prefix(InviteLadder.count))) }
        guard API.token != nil else { return nil }
        return try? await API.call("GET", "/me/invited", as: InvitedPeople.self)
    }

    /// "Dheeraj, Nina and 5 more", out of `total`. Nil when there's nobody to name.
    func names(of total: Int) -> String? {
        let n = people.map { $0.name.split(separator: " ").first.map(String.init) ?? $0.name }
        guard let a = n.first else { return nil }
        guard n.count > 1 else { return total > 1 ? String(localized: "\(a) and \(total - 1) more") : a }
        return total > 2 ? String(localized: "\(a), \(n[1]) and \(total - 2) more") : String(localized: "\(a) and \(n[1])")
    }
}

/// Friends: the ladder as one card with rows, and one way to invite.
struct InviteLadderCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @State private var trying: ShareCardContent?
    @State private var invited: InvitedPeople?

    var body: some View {
        let n = InviteLadder.count
        VStack(alignment: .leading, spacing: 8) {
            Text("Bring friends, get perks").typo(.group).foregroundStyle(Ember.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(n == 0 ? "Bring someone in and these are yours."
                        : "\(n) people joined Chili through you.")
                .font(.subheadline).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            if let invited, let names = invited.names(of: max(n, invited.count)) {
                HStack(spacing: 12) {
                    HStack(spacing: -8) {
                        ForEach(invited.people.prefix(4)) { f in
                            Avatar(friend: f, size: 26).overlay(Circle().strokeBorder(Theme.ground, lineWidth: 1.5))
                        }
                    }
                    Text(names).font(.subheadline.weight(.medium)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 4)
                .accessibilityElement(children: .combine)
            }
            #if !APPCLIP
            FriendsOfferRow()
            #endif
            LadderRows(count: n, coloursGot: InviteReward.unlocked, tryColours: { trying = InviteReward.tryOn(store) })
                .padding(.top, 8)
            // With no friends yet, the invite is already the button at the top of the page.
            if !store.friends.isEmpty {
                InviteShareLink { Label("Invite a friend", systemImage: "person.badge.plus") }
                    .buttonStyle(EmberButtonStyle(height: 48))
                    .padding(.top, 8)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .onChange(of: n, initial: true) { _, _ in InviteReward.note() }
        // Again when your friends change: someone new may have just come through your link.
        .task(id: store.friends.count) { if let p = await InvitedPeople.load() { invited = p } }
        #if !APPCLIP
        .task { await FriendsOffer.shared.load() }
        #endif
        .fullScreenCover(item: $trying) { ShareComposer(content: $0, paint: .ember) }
    }
}

// MARK: - Pick one person from Contacts and text them the invite (nothing is uploaded; no Contacts permission)

struct PhonePicker: UIViewControllerRepresentable {
    var onPick: (_ name: String, _ phone: String) -> Void
    var onCancel: () -> Void = {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onCancel: onCancel) }
    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let vc = CNContactPickerViewController()
        vc.delegate = context.coordinator
        vc.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        vc.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        // One number: picked straight away. Several: the card opens to choose.
        vc.predicateForSelectionOfContact = NSPredicate(format: "phoneNumbers.@count == 1")
        return vc
    }
    func updateUIViewController(_ vc: CNContactPickerViewController, context: Context) {}

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onPick: (String, String) -> Void
        let onCancel: () -> Void
        init(onPick: @escaping (String, String) -> Void, onCancel: @escaping () -> Void) { self.onPick = onPick; self.onCancel = onCancel }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            guard let n = contact.phoneNumbers.first?.value.stringValue else { return }
            onPick(contact.givenName, n)
        }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect p: CNContactProperty) {
            guard let n = (p.value as? CNPhoneNumber)?.stringValue else { return }
            onPick(p.contact.givenName, n)
        }
        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { onCancel() }
    }
}

