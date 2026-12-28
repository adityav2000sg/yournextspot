import SwiftUI
import EventKit

// MARK: - Getting set up
// A short checklist on Home for a new (or freshly reset) account: the few things that make Chili fill itself in.
// Each step disappears once it's done. Closing the section removes it from Home for good; the same steps
// always stay in Profile > Get set up.

struct SetupCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var watch = CalendarWatch.shared
    var onImport: () -> Void
    var onSignIn: () -> Void
    /// Home shows it as a section of its own, with a title above the card.
    var titled = false
    /// Steps closed one by one in earlier builds stay closed.
    @AppStorage("setup.skipped") private var skippedRaw = ""
    /// Closed from Home: the whole section is gone for good (Profile keeps the steps).
    @AppStorage("setup.closed") private var closed = false
    /// On its way out: it fades first, then the saved flag catches up.
    @State private var leaving = false
    @State private var verifying = false

    // Skipped steps stay in Profile > Get set up.
    enum Step: String, CaseIterable { case signIn, calendar, lists, phone }

    private var skipped: Set<String> { Set(skippedRaw.split(separator: ",").map(String.init)) }
    private func close() {
        withAnimation(Weight.settle) { leaving = true } completion: { closed = true }
    }

    private var steps: [Step] {
        Step.allCases.filter { s in
            guard !skipped.contains(s.rawValue) else { return false }
            switch s {
            case .signIn: return !session.signedIn
            case .calendar: return watch.canAsk
            case .lists: return store.visits.count + store.wantToGo.count < 5 && RateQueue.shared.places.isEmpty
            case .phone: return session.signedIn && PhoneCheck.available && session.user?.phoneVerified != true
            }
        }
    }

    var body: some View {
        if !steps.isEmpty, !closed, !leaving, !AppConfig.demo {
            VStack(alignment: .leading, spacing: Theme.inside) {
                HStack(alignment: .center, spacing: 10) {
                    Text("Get set up").font(titled ? Typo.display(22) : Typo.headline)
                    Spacer()
                    Text(steps.count == 1 ? "1 thing left" : "\(steps.count) quick things").font(Typo.caption).foregroundStyle(Ember.ink2)
                    Button(action: close) {
                        Image(systemName: "xmark").scaledFont(11, .bold, cap: 1.35).foregroundStyle(Ember.ink2)
                            .frame(width: 28, height: 28).glass(Circle(), shadow: false)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, -8)
                    .accessibilityLabel("Close Get set up. It stays in Profile.")
                }
                .frame(height: 32)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(steps, id: \.self) { s in
                        row(s).transition(.opacity)
                        if s != steps.last { Hairline().padding(.leading, 70) }
                    }
                }
                .padding(.vertical, 4)
                .glass(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
            .sheet(isPresented: $verifying) { PhoneVerifyView() }
            .transition(.opacity)
        }
    }

    private func row(_ s: Step) -> some View {
        let (icon, title, sub): (String, String, String) = switch s {
        case .signIn: ("person.crop.circle.fill", String(localized: "Sign in"), String(localized: "Back up your map and photos, and add friends"))
        case .calendar: ("calendar.badge.clock", String(localized: "Connect your calendar"), String(localized: "We spot your bookings and remind you to log them. It stays on your phone."))
        case .lists: ("square.and.arrow.down.on.square", String(localized: "Bring your lists"), String(localized: "Paste a Notes list, or screenshot your Google or Apple Maps lists"))
        case .phone: ("phone.fill", String(localized: "Let friends find you"), String(localized: "Confirm your number so friends see you in their contacts"))
        }
        return HStack(spacing: 12) {
            Button { act(s) } label: {
                HStack(spacing: 12) {
                    Image(systemName: icon).scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Theme.onPrimary)
                        .frame(width: 42, height: 42).emberFill(RoundedRectangle(cornerRadius: Corner.small, style: .continuous), glow: false)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(Typo.headline).foregroundStyle(Theme.ink)
                        Text(sub).font(Typo.caption).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private func act(_ s: Step) {
        switch s {
        case .signIn: onSignIn()
        case .calendar: Task { await watch.connect(store: store) }
        case .lists: onImport()
        case .phone: verifying = true
        }
    }
}

/// Friends: the one setup step that belongs here, as a card rather than a switch buried in Profile.
struct PhoneFindCard: View {
    @EnvironmentObject var session: Session
    @AppStorage("friends.phoneCardHidden") private var hidden = false
    @State private var leaving = false
    @State private var verifying = false
    var body: some View {
        if PhoneCheck.available, session.signedIn, session.user?.phoneVerified != true, !hidden, !leaving {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "person.crop.circle.badge.checkmark").scaledFont(20, .semibold, cap: 1.35).foregroundStyle(Theme.onPrimary)
                    .frame(width: 44, height: 44).emberFill(RoundedRectangle(cornerRadius: Corner.small, style: .continuous), glow: false)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Let friends find you").font(Typo.headline)
                    Text("Friends who have your number can add you in one tap. We never keep the number itself.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button("Add my number") { verifying = true }
                            .scaledFont(15, .semibold).foregroundStyle(Theme.onPrimary)
                            .padding(.horizontal, 14).padding(.vertical, 8).emberFill(Capsule())
                        Button("Not now") {
                            // A saved setting changes outside the animation, so the card used to blink out.
                            withAnimation(Weight.settle) { leaving = true } completion: { hidden = true }
                        }
                        .scaledFont(15, .medium).foregroundStyle(Ember.ink2)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Button { withAnimation(Weight.settle) { leaving = true } completion: { hidden = true } } label: {
                    Image(systemName: "xmark").scaledFont(12, .bold, cap: 1.35).foregroundStyle(Ember.ink2)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close")
            }
            .sheet(isPresented: $verifying) { PhoneVerifyView() }
            .transition(.opacity)
        }
    }
}

/// The sheets Profile's "Get set up" rows open. They're presented from the List, not the Section:
/// a .sheet on a Section is copied onto every row inside it, and those copies fight over the one
/// flag, so the sheet popped up and vanished straight away.
enum SetupSheet: String, Identifiable {
    case lists, phone, calendar
    var id: String { rawValue }
}

/// Profile: the same setup steps, always here, so dismissing them from Home never loses them.
struct SetupSection: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var watch = CalendarWatch.shared
    @AppStorage("setup.skipped") private var skippedRaw = ""
    @Binding var sheet: SetupSheet?
    @State private var calendarStatus = EKEventStore.authorizationStatus(for: .event)

    var body: some View {
        Section {
            row("calendar.badge.clock", String(localized: "Calendar bookings"), calendarNote) {
                switch calendarStatus {
                case .notDetermined:
                    Task { await watch.connect(store: store); calendarStatus = EKEventStore.authorizationStatus(for: .event) }
                case .fullAccess: sheet = .calendar
                default: if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
            row("square.and.arrow.down.on.square", String(localized: "Bring your lists"), String(localized: "Notes, Google or Apple Maps lists, screenshots, or a CSV")) { sheet = .lists }
            if PhoneCheck.available {
                row("phone.fill", String(localized: "Let friends find you by phone"), phoneNote) {
                    if session.signedIn && session.user?.phoneVerified != true { sheet = .phone }
                }
                .disabled(!session.signedIn || session.user?.phoneVerified == true)
            }
            if !skippedRaw.isEmpty {
                Button("Show these on Home again") { withAnimation { skippedRaw = "" } }
                    .foregroundStyle(Theme.primaryText)
            }
        } header: { Text("Get set up") }
        .onAppear { calendarStatus = EKEventStore.authorizationStatus(for: .event) }
    }

    private var calendarNote: String {
        switch calendarStatus {
        case .fullAccess: watch.unlogged.isEmpty ? String(localized: "Connected") : String(localized: "Connected · \(watch.unlogged.count) to log")
        case .notDetermined: String(localized: "Spot your bookings and get reminded to log them")
        default: String(localized: "Turned off. Tap to allow it in Settings")
        }
    }
    private var phoneNote: String {
        if !session.signedIn { return String(localized: "Sign in first") }
        if session.user?.phoneVerified == true { return PhoneCheck.last4.map { String(localized: "On · number ending \($0)") } ?? String(localized: "On") }
        return String(localized: "Confirm your number with a one-time code")
    }

    private func row(_ icon: String, _ title: String, _ sub: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 12) {
                Image(systemName: icon).scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Theme.onPrimary)
                    .frame(width: 32, height: 32).emberFill(RoundedRectangle(cornerRadius: 9, style: .continuous), glow: false)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).foregroundStyle(Theme.ink)
                    Text(sub).font(Typo.caption).foregroundStyle(Ember.ink2)
                }
                Spacer(minLength: 0)
            }
        }
    }
}
