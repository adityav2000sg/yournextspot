import SwiftUI
import EventKit

// MARK: - Getting set up
// The steps that make Chili fill itself in, always in Profile > Get set up. Home offers them one at a time (NextUp.swift).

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
                    .frame(width: 44, height: 44).emberFill(RoundedRectangle(cornerRadius: 13, style: .continuous), glow: false)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Let friends find you").font(Typo.headline)
                    Text("Friends who have your number can add you in one tap. We never keep the number itself.")
                        .font(Typo.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button("Add my number") { verifying = true }
                            .scaledFont(15, .semibold).foregroundStyle(Theme.onPrimary)
                            .padding(.horizontal, 14).padding(.vertical, 8).emberFill(Capsule())
                        Button("Not now") {
                            // A saved setting changes outside the animation, so the card used to blink out.
                            withAnimation(.smooth(duration: 0.35)) { leaving = true } completion: { hidden = true }
                        }
                        .scaledFont(15, .medium).foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Button { withAnimation(.smooth(duration: 0.35)) { leaving = true } completion: { hidden = true } } label: {
                    Image(systemName: "xmark").scaledFont(12, .bold, cap: 1.35).foregroundStyle(.secondary)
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
                    Text(sub).font(Typo.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }
}
