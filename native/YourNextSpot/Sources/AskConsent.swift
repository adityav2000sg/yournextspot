#if !APPCLIP
import SwiftUI

/// Whether Claude, made by Anthropic, may read this person's questions. Kept on this phone for each account. Until there's a
/// yes, AskTalk.understand sends nothing, and it's the only thing that sends a question anywhere.
@MainActor
final class AskConsent: ObservableObject {
    static let shared = AskConsent()
    private static func key(_ user: String) -> String { "ask.claude." + user }

    /// Nil: never asked. Nobody signed in has said nothing either.
    var said: Bool? {
        guard let me = Session.shared.user?.id else { return nil }
        #if DEBUG
        // UI tests about everything else start with a yes.
        if Launch.has("-askYes") { return true }
        #endif
        return UserDefaults.standard.object(forKey: Self.key(me)) as? Bool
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
    var done: (Bool) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Before your first question").typo(.title).foregroundStyle(Ember.ink)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("ask.consent")
            Text("To understand you, Chili sends the words you type and today's date to Claude, an AI made by Anthropic. Never your visits, your photos, your name or where you are.")
                .font(Typo.body).foregroundStyle(Ember.ink.opacity(0.85)).padding(.top, 8)
            Link(destination: AppConfig.apiBase.appendingPathComponent("privacy")) {
                Text("Privacy policy").font(Typo.secondary).foregroundStyle(Ember.link).frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("ask.consent.policy")
            EmberButton(title: String(localized: "Sounds good")) { done(true) }.padding(.top, 8).accessibilityIdentifier("ask.consent.yes")
            Button { done(false) } label: {
                Text("Not now").font(Typo.body).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.pressable).padding(.top, 8).accessibilityIdentifier("ask.consent.no")
        }
        .fixedSize(horizontal: false, vertical: true)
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
            if consent.isYes { Text("Chili sends the words you type in Ask and today's date to Claude, an AI made by Anthropic. Never your visits, your photos, your name or where you are.") }
            else { Text("Off, Ask matches your words on your phone.") }
        }
    }
}
#endif
