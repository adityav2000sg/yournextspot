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
            HStack(alignment: .top, spacing: 16) {
                IconTile(icon: "person.crop.circle.badge.checkmark", side: 44, glyph: 20)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Let friends find you").font(Typo.headline)
                    Text("Friends who have your number can add you in one tap. We never keep the number itself.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        Button("Add my number") { verifying = true }
                            .scaledFont(15, .semibold).foregroundStyle(Theme.onPrimary)
                            .padding(.horizontal, 16).padding(.vertical, 8).emberFill(Capsule())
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
            .sheetClearOfPull(isPresented: $verifying) { PhoneVerifyView() }
            .transition(.opacity)
        }
    }
}

/// What Get set up opens.
enum SetupSheet: String, Identifiable {
    case notes, screenshots, file, phone, calendar
    var id: String { rawValue }
}

/// Profile: the same setup steps, always here, so dismissing them from Home never loses them. The calendar leads, with what's
/// left to check in it; then each kind of list on its own row.
struct SetupPage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var watch = CalendarWatch.shared
    @AppStorage("setup.skipped") private var skippedRaw = ""
    @State private var sheet: SetupSheet?
    @State private var ask: ProAsk?
    @ObservedObject private var pro = Pro.shared
    @State private var calendarStatus = EKEventStore.authorizationStatus(for: .event)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Get set up").typo(.large).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    if calendarFirst { calendar }
                }
                VStack(alignment: .leading, spacing: 4) {
                    EmberTitle(title: String(localized: "Add places from your lists"))
                    VStack(spacing: 0) {
                        row("note.text", "Apple Notes", String(localized: "Copy a note and paste it")) { sheet = .notes }
                        Hairline()
                        row("map", "Google Maps", String(localized: "Choose screenshots of a list")) { sheet = .screenshots }
                        Hairline()
                        row("location", "Apple Maps", String(localized: "Choose screenshots of a guide")) { sheet = .screenshots }
                        Hairline()
                        row("doc", String(localized: "A file"), String(localized: "CSV, Excel or a Google Maps export")) { sheet = .file }
                    }
                }
                #if !APPCLIP
                if !calendarFirst {
                    VStack(alignment: .leading, spacing: 4) {
                        EmberTitle(title: String(localized: "Calendar"))
                        Button { ask = .calendar(trip: false) } label: {
                            EmberRowLabel(icon: "calendar", title: String(localized: "Connect your calendar"), subtitle: String(localized: "Chili finds your bookings and reminds you to log them.")) { ProPill(); EmberChevron() }
                        }
                        .buttonStyle(.row).accessibilityIdentifier("setup.calendar")
                    }
                }
                #endif
                if PhoneCheck.available {
                    VStack(alignment: .leading, spacing: 4) {
                        EmberTitle(title: String(localized: "Friends"))
                        row("phone", String(localized: "Let friends find you by phone"), phoneNote) { sheet = .phone }
                            .disabled(!session.signedIn || session.user?.phoneVerified == true)
                    }
                }
                if !skippedRaw.isEmpty {
                    Button("Show these on Home again") { withAnimation { skippedRaw = "" } }.buttonStyle(QuietButtonStyle(height: 44))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationBarTitleDisplayMode(.inline).groundBar()
        .onAppear { calendarStatus = EKEventStore.authorizationStatus(for: .event) }
        .proAsk($ask, then: connect)
        .sheet(item: $sheet) { which in
            switch which {
            case .notes: ImportHistoryView()
            case .screenshots: ImportHistoryView(from: .screenshots)
            case .file: ImportHistoryView(from: .file)
            case .phone: PhoneVerifyView()
            case .calendar: WalkBackView()
            }
        }
    }

    /// It leads while there's something in it to do. Without Pro it's one row, after what's free.
    private var calendarFirst: Bool { FreeRules.calendar || !watch.unlogged.isEmpty }

    private func connect() {
        // Allowed before, or turned off in Settings: nothing more to ask iOS.
        Task { await watch.connect(store: store); calendarStatus = EKEventStore.authorizationStatus(for: .event) }
    }

    @ViewBuilder private var calendar: some View {
        let left = watch.unlogged.count
        // Found while it was connected: still theirs to answer.
        if !FreeRules.calendar {
            lead(String(localized: "\(left) visits to check"), String(localized: "From your calendar")) { sheet = .calendar }
        } else { switch calendarStatus {
        case .fullAccess where left == 0:
            row("calendar", String(localized: "Calendar connected"), String(localized: "No visits to check")) { sheet = .calendar }
        case .fullAccess: lead(String(localized: "\(left) visits to check"), String(localized: "Calendar connected")) { sheet = .calendar }
        case .notDetermined:
            lead(String(localized: "Connect your calendar"), String(localized: "Chili finds your bookings and reminds you to log them.")) {
                connect()
            }
        default:
            lead(String(localized: "Allow calendar access"), String(localized: "It's turned off in Settings.")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        } }
    }

    private func lead(_ title: String, _ line: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 12) {
                    mark("calendar")
                    Text(line).font(.system(.body, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(alignment: .bottom, spacing: 16) {
                    Text(title).typo(.title).frame(maxWidth: .infinity, alignment: .leading)
                    mark("chevron.right")
                }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Ember.paper).padding(16)
            .background { KindLight(kind: .restaurant) }
            .clipShape(Corner.shape(Corner.hero))
        }
        .buttonStyle(.pressable).accessibilityIdentifier("setup.calendar")
    }
    private func mark(_ icon: String) -> some View {
        Image(systemName: icon).scaledFont(17, .bold, cap: 1.2).foregroundStyle(Theme.inkOnLight)
            .frame(width: 44, height: 44).background(Ember.paper, in: Circle()).accessibilityHidden(true)
    }

    private var phoneNote: String {
        if !session.signedIn { return String(localized: "Sign in first") }
        if session.user?.phoneVerified == true { return PhoneCheck.last4.map { String(localized: "On, number ending \($0)") } ?? String(localized: "On") }
        return String(localized: "Confirm your number with a one-time code")
    }

    private func row(_ icon: String, _ title: String, _ sub: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) { EmberRowLabel(icon: icon, title: title, subtitle: sub) }.buttonStyle(.row)
    }
}
