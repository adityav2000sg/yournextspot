#if !APPCLIP
import SwiftUI

/// Whether Claude, made by Anthropic, may read this person's questions. Kept on this phone for each account. Until there's a
/// yes, AskTalk.understand and TripMaker.online send nothing, and they're the only things that send a sentence anywhere.
@MainActor
final class AskConsent: ObservableObject {
    static let shared = AskConsent()
    /// `2`: what is sent grew with conversations (the city, and the places Chili could suggest), so a yes from before is asked for again.
    private static func key(_ user: String) -> String { "ask.claude.2." + user }
    private static func first(_ user: String) -> String { "ask.claude." + user }

    /// Nil: never asked. Nobody signed in has said nothing either.
    var said: Bool? {
        guard let me = Session.shared.user?.id else { return nil }
        #if DEBUG
        // UI tests about everything else start with a yes.
        if Launch.has("-askYes") { return true }
        #endif
        // A no from before still stands.
        return UserDefaults.standard.object(forKey: Self.key(me)) as? Bool ?? (UserDefaults.standard.object(forKey: Self.first(me)) as? Bool == false ? false : nil)
    }
    var isYes: Bool { said == true }

    func say(_ yes: Bool) {
        guard let me = Session.shared.user?.id else { return }
        objectWillChange.send()
        UserDefaults.standard.set(yes, forKey: Self.key(me))
    }
}

/// Before the first question goes anywhere: what is sent, to whom, and a yes or a no.
struct AskConsentWords: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Before we start").typo(.title).foregroundStyle(Ember.ink)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("ask.consent")
            Text("To understand you and choose well, Chili sends what you type here and when you plan a trip, today's date, the city you ask about and places it could suggest to Claude, an AI made by Anthropic. Never your visits, your photos, your name or your exact location.")
                .font(Typo.body).foregroundStyle(Ember.ink.opacity(0.85)).padding(.top, 8)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The yes, the no and the privacy policy, at the foot of the page in the text box's place: all in sight whatever the size of the words above.
struct AskConsentButtons: View {
    var done: (Bool) -> Void
    var body: some View {
        VStack(spacing: 0) {
            EmberButton(title: String(localized: "Sounds good")) { done(true) }.accessibilityIdentifier("ask.consent.yes")
            // Side by side, or one under the other when the words are too large for that.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { no; policy }
                VStack(spacing: 0) { no; policy }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, Theme.margin).padding(.vertical, 8)
        .background(AskShapeView.ground)
    }
    private var no: some View {
        Button { done(false) } label: {
            Text("Not now").font(Typo.body).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.pressable).accessibilityIdentifier("ask.consent.no")
    }
    private var policy: some View {
        Link(destination: AppConfig.apiBase.appendingPathComponent("privacy")) {
            Text("Privacy policy").font(Typo.body).foregroundStyle(Ember.link).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("ask.consent.policy")
    }
}

/// The one switch, in Profile's privacy page.
struct AskConsentRow: View {
    @ObservedObject private var consent = AskConsent.shared
    var body: some View {
        Section {
            Toggle("Let Claude read my questions", isOn: Binding(get: { consent.isYes }, set: { consent.say($0) }))
                .tint(Ember.ember).accessibilityIdentifier("askClaude")
        } header: { Text("Ask") } footer: {
            if consent.isYes { Text("Chili sends what you type in Ask and when you plan a trip, today's date, the city you ask about and places it could suggest to Claude, an AI made by Anthropic. Never your visits, your photos, your name or your exact location.") }
            else { Text("Off, Ask matches your words on your phone.") }
        }
    }
}
#endif
