import SwiftUI
import Contacts
import ContactsUI
import MessageUI

// MARK: - The invite ladder: 1 friend = a Founding stamp, 3 = Ember and Saffron, 10 = the Scoville card finish
//
// Counted by the server (`invitedCount` on /me: people who joined through you). Nothing in Chili ever waits on
// it: the rewards are extras, never a gate (App Review 3.2.2). A reward once earned stays, even if the count drops.

enum InviteLadder {
    static let founding = 1, colours = 3, scoville = 10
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
    @MainActor static var isFounder: Bool { Session.shared.user?.founder == true }
    @MainActor static var hasFounding: Bool { isFounder || count >= founding }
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
    /// Scoville: deep chili red falling into ember, a low ember light in the corner. Premium, not loud.
    static let scoville = CardFinish(top: Color(uiColor: UIColor(hex: 0x9C1A1E)), base: Color(uiColor: UIColor(hex: 0x4A060C)),
                                     glow: Color(uiColor: UIColor(hex: 0xE8502E)), ink: Color(uiColor: UIColor(hex: 0xFFF3E8)),
                                     sub: Color(uiColor: UIColor(hex: 0xF2A88E)))
}

/// The Founding stamp on the Chili card: a small seal, for the first friend you brought.
struct FoundingStamp: View {
    var ink: Color
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "seal.fill").scaledFont(10, .bold, cap: 1.35)
            Text("Founding").scaledFont(11.5, .semibold, cap: 1.5)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 8).frame(height: 22)
        .overlay(Capsule().strokeBorder(ink.opacity(0.45), lineWidth: 1))
        .accessibilityLabel("Founding stamp")
    }
}

/// The three rungs as rows: done, or how many to go. Shared by Friends and the onboarding step.
struct LadderRows: View {
    var count: Int
    /// Ember and Saffron are also yours from three friends on Chili (the reward before the ladder): never taken back.
    var coloursGot = false
    /// In Friends: "Try" on the colours and a switch for the finish once they're yours. Onboarding just shows them.
    var actions = true
    var tryColours: () -> Void = {}
    @AppStorage(InviteLadder.finishKey) private var finish = ""

    var body: some View {
        VStack(spacing: 0) {
            row(InviteLadder.founding, icon: "seal", title: String(localized: "Founding stamp"),
                text: count >= InviteLadder.founding || InviteLadder.isFounder ? String(localized: "It's on your Chili card.")
                                                                               : String(localized: "On your Chili card, once someone you invited joins.")) {
                if actions { Button("See it") { AppRouter.shared.tab = "passport" }.buttonStyle(.textLink).frame(minWidth: 44, minHeight: 44) }
            }
            Hairline().padding(.leading, 58)
            row(InviteLadder.colours, icon: "paintpalette", title: String(localized: "Ember and Saffron"), text: String(localized: "Two share card colours, yours for good.")) {
                if actions { Button("Try") { tryColours() }.buttonStyle(.textLink).frame(minWidth: 44, minHeight: 44) }
            }
            Hairline().padding(.leading, 58)
            row(InviteLadder.scoville, icon: "flame", title: String(localized: "Scoville finish"), text: String(localized: "A deep chili card, for bringing ten.")) {
                if actions {
                    Toggle("Scoville on your card", isOn: Binding(get: { finish == "scoville" }, set: { Pro.shared.wear($0 ? "scoville" : "") }))
                        .labelsHidden().tint(Ember.ember)
                        .sensoryFeedback(.impact(weight: .light), trigger: finish)
                }
            }
        }
    }

    private func row<T: View>(_ goal: Int, icon: String, title: String, text: String, @ViewBuilder done: () -> T) -> some View {
        let got = InviteLadder.isFounder || count >= goal || (goal == InviteLadder.colours && coloursGot)
        return HStack(spacing: 14) {
            ZStack {
                Circle().fill(got ? AnyShapeStyle(Ember.fill) : AnyShapeStyle(Ember.wash))
                Image(systemName: got ? icon + ".fill" : icon).font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(got ? .white : Ember.ink2)
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // Yours or not, in words: the icon's colour alone didn't say.
                if got {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark").font(.caption2.weight(.bold))
                        Text("Earned").font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(Ember.kicker)
                } else {
                    Text("\(goal) friends").font(.caption.weight(.semibold)).foregroundStyle(Ember.ink3)
                }
                Text(title).font(.headline).foregroundStyle(got ? Ember.ink : Ember.ink2)
                Text(text).font(.subheadline).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if got {
                done()
                if !actions { Image(systemName: "checkmark.circle.fill").foregroundStyle(Ember.ember).accessibilityHidden(true) }
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill").font(.caption2)
                    Text("\(goal - count) to go").font(.subheadline.weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(Ember.ink3)
                .fixedSize()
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
        VStack(alignment: .leading, spacing: 6) {
            Text("Bring friends, get perks").font(Typo.display(22)).foregroundStyle(Ember.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(n == 0 ? "Nobody's joined through you yet. Be the first to bring someone."
                        : "\(n) people joined Chili through you.")
                .font(.subheadline).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            if let invited, let names = invited.names(of: max(n, invited.count)) {
                HStack(spacing: 10) {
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
            LadderRows(count: n, coloursGot: InviteReward.unlocked, tryColours: { trying = InviteReward.tryOn(store) })
                .padding(.top, 6)
            InviteShareLink { Label("Invite a friend", systemImage: "person.badge.plus") }
                .buttonStyle(EmberButtonStyle(height: 48))
                .padding(.top, 8)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .onChange(of: n, initial: true) { _, _ in InviteReward.note() }
        // Again when your friends change: someone new may have just come through your link.
        .task(id: store.friends.count) { if let p = await InvitedPeople.load() { invited = p } }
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

/// A row that opens the picker, then Messages with the invite filled in. No Messages (an iPad, a simulator):
/// the share sheet instead.
struct TextAFriendRow<Label: View>: View {
    @ViewBuilder var label: () -> Label
    @State private var picking = false
    @State private var texting: (name: String, phone: String)?
    @State private var sharing = false
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            if MFMessageComposeViewController.canSendText() { picking = true } else { sharing = true }
        } label: { label() }
        .buttonStyle(.row)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .sheet(isPresented: $picking) {
            PhonePicker { name, phone in
                picking = false
                Task { try? await Task.sleep(for: .milliseconds(500)); texting = (name, phone) }
            } onCancel: { picking = false }
            .ignoresSafeArea()
        }
        .sheet(isPresented: Binding(get: { texting != nil }, set: { if !$0 { texting = nil } })) {
            if let t = texting {
                MessageComposer(recipient: t.phone, body: InviteLadder.message(InviteLadder.link)).ignoresSafeArea()
            }
        }
        .sheet(isPresented: $sharing) {
            ActivitySheet(items: [InviteLadder.message(InviteLadder.link)]).presentationDetents([.medium, .large])
        }
    }
}
