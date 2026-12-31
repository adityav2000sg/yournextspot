import SwiftUI

// MARK: - After the first open: one quiet card at a time
//
// What used to be asked on the way in (your list, your bookings, a friend, what you don't eat) is offered here instead,
// one card, never a stack. Closing one is a no for good, and the next waits for another day. All of it stays in Profile and Friends.

@MainActor
final class NextUp: ObservableObject {
    static let shared = NextUp()
    enum Step: String, CaseIterable { case howWasIt, lists, signIn, friend, calendar, diet, phone }

    @Published private(set) var closed: Set<String>
    /// Nothing more today: you just closed or finished one.
    @Published private(set) var restUntil: Date
    private let box = UserDefaults.standard

    private init() {
        // Steps skipped one by one in earlier builds stay skipped, and so does the whole section if it was closed.
        var c = Set((box.string(forKey: "nextUp.closed") ?? "").split(separator: ",").map(String.init))
        c.formUnion((box.string(forKey: "setup.skipped") ?? "").split(separator: ",").map(String.init))
        closed = c
        restUntil = box.object(forKey: "nextUp.rest") as? Date ?? .distantPast
    }

    func close(_ s: Step) {
        closed.insert(s.rawValue)
        box.set(closed.sorted().joined(separator: ","), forKey: "nextUp.closed")
        rest()
    }
    func rest() {
        restUntil = Calendar.current.startOfDay(for: .now.addingTimeInterval(86_400))
        box.set(restUntil, forKey: "nextUp.rest")
    }

    func current(store: Store, session: Session, calendar: CalendarWatch, diet: Dietary, skipping: Step? = nil) -> Step? {
        #if DEBUG
        if let s = Launch.value("-nextUp").flatMap(Step.init(rawValue:)) { return s }
        #endif
        guard !AppConfig.demo, !box.bool(forKey: "setup.closed"), Date.now >= restUntil else { return nil }
        return Step.allCases.first { s in
            guard !closed.contains(s.rawValue), s != skipping else { return false }
            switch s {
            // After your first log, before anything else: the alert that names the place is what brings the second one.
            case .howWasIt: return !store.visits.isEmpty && !WalkPast.shared.enabled
            case .signIn: return !session.signedIn
            case .lists: return store.visits.count + store.wantToGo.count < 8 && RateQueue.shared.places.isEmpty
            case .friend: return session.signedIn && store.friends.isEmpty
            case .calendar: return calendar.canAsk
            // Anyone who has been here a while has had this question already.
            case .diet: return diet.needs.isEmpty && store.visits.count < 15
            case .phone: return session.signedIn && PhoneCheck.available && session.user?.phoneVerified != true
            }
        }
    }
}

struct NextUpCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var next = NextUp.shared
    @ObservedObject private var calendar = CalendarWatch.shared
    @ObservedObject private var diet = Dietary.shared
    var onImport: () -> Void
    var onSignIn: () -> Void
    /// The card above already offers to bring your list in: not asked twice.
    var listsAsked = false
    @State private var sheet: Sheet?
    @State private var locationOff = false
    enum Sheet: String, Identifiable { case friend, diet, phone; var id: String { rawValue } }

    var body: some View {
        if let s = next.current(store: store, session: session, calendar: calendar, diet: diet, skipping: listsAsked ? .lists : nil) {
            let (icon, title, sub) = words(s)
            HStack(spacing: 0) {
                Button { act(s) } label: {
                    HStack(spacing: 16) {
                        Image(systemName: icon).scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Ember.link)
                            .frame(width: 42, height: 42).background(Ember.wash, in: Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title).font(.headline).foregroundStyle(Ember.ink)
                            Text(sub).font(.subheadline).foregroundStyle(Ember.ink2)
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 16).padding(.vertical, 12).contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                Button { withAnimation(.smooth(duration: 0.35)) { next.close(s) } } label: {
                    Image(systemName: "xmark").scaledFont(12, .bold, cap: 1.35).foregroundStyle(Ember.ink3).frame(width: 48, height: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .transition(.opacity)
            .alert("Location is off for Chili. Turn it on in Settings and Chili can ask how it was.", isPresented: $locationOff) {
                Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                Button("Not now", role: .cancel) {}
            }
            .sheet(item: $sheet) { what in
                switch what {
                case .friend: AddFriendsSheet()
                case .phone: PhoneVerifyView()
                case .diet: DietSheet { next.close(.diet) }
                }
            }
        }
    }

    private func words(_ s: NextUp.Step) -> (String, String, String) {
        switch s {
        case .howWasIt: ("moon.stars.fill", String(localized: "Let Chili ask how it was"), String(localized: "It notices when you're at a restaurant, café or bar, and you rate it from your lock screen."))
        case .signIn: ("person.crop.circle.fill", String(localized: "Keep your spots safe"), String(localized: "Sign in and they're on any phone you pick up next."))
        case .lists: ("list.bullet", String(localized: "Bring in your list"), String(localized: "Notes, Google or Apple Maps, or a screenshot."))
        case .friend: ("person.badge.plus", String(localized: "Add a friend"), String(localized: "See their spots and settle where to go."))
        case .calendar: ("calendar", String(localized: "Find your bookings"), String(localized: "From your calendar, on this phone only."))
        case .diet: ("leaf", String(localized: "Anything you don't eat?"), String(localized: "Picks lean your way."))
        case .phone: ("phone.fill", String(localized: "Let friends find you"), String(localized: "Confirm your number so friends see you in their contacts"))
        }
    }

    private func act(_ s: NextUp.Step) {
        switch s {
        case .howWasIt:
            // Refused earlier: it went on without a word and never asked about anything.
            if WalkPast.shared.refused { locationOff = true } else { WalkPast.shared.setEnabled(true); next.rest() }
        case .signIn: onSignIn()
        case .lists: onImport()
        case .friend: sheet = .friend
        case .calendar: Task { await calendar.connect(store: store); next.rest() }
        case .diet: sheet = .diet
        case .phone: sheet = .phone
        }
    }
}

/// Never two asks on Home at once.
struct NextOrFirstThree: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var next = NextUp.shared
    @ObservedObject private var calendar = CalendarWatch.shared
    @ObservedObject private var diet = Dietary.shared
    var onImport: () -> Void
    var onSignIn: () -> Void
    var onSearch: (Experience) -> Void
    var body: some View {
        if next.current(store: store, session: session, calendar: calendar, diet: diet) != nil {
            NextUpCard(onImport: onImport, onSignIn: onSignIn)
        } else {
            FirstThreeCard(onSearch: onSearch)
        }
    }
}

private struct DietSheet: View {
    var done: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Anything you don't eat?").typo(.title).foregroundStyle(Ember.ink)
                    Text("Pick any that apply and picks lean your way. Nothing picked means anything goes.").font(Typo.body).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    DietaryChips()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            PrimaryButton(title: String(localized: "Done")) { dismiss(); done() }.padding(.horizontal, Theme.margin).padding(.bottom, 12)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.ground)
    }
}
