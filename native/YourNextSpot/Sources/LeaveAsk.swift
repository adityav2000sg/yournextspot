import SwiftUI

// MARK: - After a logged place: should Chili ask by itself next time?

/// One screen, once, after Done on a finished visit's card: alerts and location together, so the next place is asked about
/// without opening Chili. It takes the place of the "Hear what friends think" row on that card, so nobody is asked twice.
@MainActor
enum LeaveAsk {
    private static let key = "leaveAsk.shown"
    private static var shownNow = false

    /// Not asked before, not on already, and location hasn't been refused (then only iOS Settings could turn it on).
    static var due: Bool {
        #if APPCLIP
        return false
        #else
        // -leaveAsk: once a launch whatever was answered before, for tests and pictures.
        if Launch.has("-leaveAsk") { return !shownNow }
        if AppConfig.demo || UserDefaults.standard.bool(forKey: key) { return false }
        return !WalkPast.shared.enabled && !WalkPast.shared.refused
        #endif
    }

    /// Answered one way or the other: Home's card doesn't ask it again.
    static var seen: Bool { shownNow || UserDefaults.standard.bool(forKey: key) }

    static func shown() {
        shownNow = true
        UserDefaults.standard.set(true, forKey: key)
        #if !APPCLIP
        // Pro isn't brought up on top of this one.
        ProNudge.shared.use()
        #endif
    }
}

struct LeaveAskView: View {
    /// Answered either way. Whoever shows this takes everything away at once: closed by itself first, the finished card
    /// and then the form would each show again on the way out.
    var onClose: () -> Void
    @State private var busy = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Want Chili to ask how it was after each place?")
                        .typo(.large).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("When you've been at a restaurant, café or bar for a while, Chili sends you an alert. Hold it, pick how it was, and the visit is logged.")
                        .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, -8)
                    VStack(spacing: 8) {
                        need("bell.badge", String(localized: "Alerts"), String(localized: "So the question can reach you."))
                        need("location", String(localized: "Location, set to Always"), String(localized: "So Chili can tell you stopped somewhere while it's closed. Where you go stays on your phone until you log it."))
                    }
                    .padding(.top, 8)
                    Text("iPhone asks you for both next. You can turn this off in Chili's settings, under Notifications.")
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 32).padding(.bottom, 16)
                .readableColumn()
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 8) {
                PrimaryButton(title: String(localized: "Yes, ask me")) { yes() }
                    .accessibilityIdentifier("leaveAskYes")
                // The whole 44 points take the tap, not only the words.
                Button(action: onClose) {
                    Text("Not now").frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.textLink)
                .accessibilityIdentifier("leaveAskNo")
            }
            .disabled(busy)
            .padding(.horizontal, Theme.margin).padding(.bottom, 8)
        }
        .background(Theme.ground)
        .onAppear { LeaveAsk.shown() }
    }

    private func need(_ icon: String, _ title: String, _ why: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon).scaledFont(17, .medium, cap: 1.35).foregroundStyle(Ember.ink).frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Typo.headline).foregroundStyle(Ember.ink)
                Text(why).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .quiet(Corner.shape(Corner.tile))
        .accessibilityElement(children: .combine)
    }

    /// iPhone's own two questions, one after the other, then back to where you were.
    private func yes() {
        guard !busy else { return }
        busy = true
        Task {
            #if !APPCLIP
            // The demo has no permissions to give: the screen closes and nothing is asked.
            if !AppConfig.demo {
                await Push.ask()
                WalkPast.shared.setEnabled(true)
            }
            #endif
            onClose()
        }
    }
}
