import SwiftUI
import AuthenticationServices

// MARK: - Sign-in methods (S4): every way into this account, and Link for the ones it doesn't have yet.
// Linking Apple on iPhone and Google on Android (or the other way round) keeps one person in one Chili.

/// Asks Apple for an ID token without signing in: the same Sign in with Apple sheet, as a one-off request.
@MainActor
final class AppleIDTokenRequest: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var cont: CheckedContinuation<String?, Error>?
    private static var live: AppleIDTokenRequest?

    /// The identity token, or nil when they cancel.
    static func token() async throws -> String? {
        let me = AppleIDTokenRequest()
        live = me
        defer { live = nil }
        return try await withCheckedThrowingContinuation { c in
            me.cont = c
            let req = ASAuthorizationAppleIDProvider().createRequest()
            req.requestedScopes = [.email]
            let ctl = ASAuthorizationController(authorizationRequests: [req])
            ctl.delegate = me
            ctl.presentationContextProvider = me
            ctl.performRequests()
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        let token = (authorization.credential as? ASAuthorizationAppleIDCredential)?.identityToken.flatMap { String(data: $0, encoding: .utf8) }
        MainActor.assumeIsolated {
            if let token { cont?.resume(returning: token) } else { cont?.resume(throwing: APIError.server(String(localized: "Apple sign-in didn't finish. Try again."))) }
            cont = nil
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        let cancelled = (error as? ASAuthorizationError)?.code == .canceled
        MainActor.assumeIsolated {
            if cancelled { cont?.resume(returning: nil) } else { cont?.resume(throwing: APIError.server(String(localized: "Apple sign-in didn't finish. Try again."))) }
            cont = nil
        }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
        }
    }
}

struct SignInMethodsPage: View {
    @EnvironmentObject var session: Session
    @State private var busy: String?
    @State private var failure: (provider: String, text: String)?
    @State private var linked = 0
    /// DEBUG `-demo -signIns`: Apple only, so both other rows show.
    @State private var demo: [String] = ["apple"]

    static var demoData: Bool {
        #if DEBUG
        return AppConfig.demo && Launch.has("-signIns")
        #else
        return false
        #endif
    }

    private var methods: [String]? { Self.demoData ? demo : session.user?.signIns }

    var body: some View {
        SettingsPage(String(localized: "Sign-in methods")) {
            if let have = methods {
                Section {
                    row("apple", icon: "apple.logo", title: "Apple", have: have)
                    if !AppConfig.googleClientID.isEmpty {
                        row("google", icon: "g.circle.fill", title: "Google", have: have)
                    }
                    emailRow(have)
                } footer: {
                    Text("Link the others and any of them opens this same Chili, on iPhone, iPad or Android. Nothing is shared with Apple or Google.")
                }
            } else {
                Section {
                    LoadFailedRow(title: String(localized: "Couldn't check your sign-ins."), subtitle: String(localized: "Check your connection, then try again.")) { await session.refresh() }
                }
            }
        }
        .sensoryFeedback(.success, trigger: linked)
        .task { if !Self.demoData { await session.refresh() } }
    }

    @ViewBuilder private func row(_ provider: String, icon: String, title: String, have: [String]) -> some View {
        let on = have.contains(provider)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                SettingsIcon(icon)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(.body, weight: .semibold))
                    Text(on ? "Linked" : "Not linked yet").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                Spacer(minLength: 8)
                if on {
                    Image(systemName: "checkmark.circle.fill").scaledFont(20, .semibold).foregroundStyle(Theme.green)
                        .accessibilityHidden(true)
                } else if busy == provider {
                    ProgressView().frame(minWidth: 72, minHeight: 36)
                } else {
                    Button("Link") { Task { await link(provider) } }
                        .buttonStyle(.ember(height: 36, wide: false))
                        .disabled(busy != nil)
                        .accessibilityLabel("Link \(title)")
                }
            }
            if let f = failure, f.provider == provider {
                Text(f.text).font(.system(.footnote, weight: .medium)).foregroundStyle(Ember.link)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .animation(.easeOut(duration: 0.2), value: failure?.text)
    }

    @ViewBuilder private func emailRow(_ have: [String]) -> some View {
        let on = have.contains("email")
        HStack(spacing: 12) {
            SettingsIcon("envelope.fill")
            VStack(alignment: .leading, spacing: 2) {
                Text("Email code").font(.system(.body, weight: .semibold))
                Text(!on ? String(localized: "Comes with a real email on your Apple or Google sign-in")
                     : session.user?.email.map { String(localized: "A code to \($0) gets you in") } ?? String(localized: "A code to your email gets you in"))
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if on {
                Image(systemName: "checkmark.circle.fill").scaledFont(20, .semibold).foregroundStyle(Theme.green)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func link(_ provider: String) async {
        failure = nil
        if Self.demoData {
            busy = provider
            try? await Task.sleep(for: .milliseconds(700))
            demo.append(provider); busy = nil; linked += 1
            return
        }
        do {
            let token = provider == "apple" ? try await AppleIDTokenRequest.token() : try await session.googleIDToken()
            guard let token else { return }   // cancelled: nothing to say
            busy = provider
            defer { busy = nil }
            try await session.link(provider: provider, idToken: token)
            linked += 1
        } catch {
            failure = (provider, (error as? LocalizedError)?.errorDescription ?? String(localized: "That didn't link. Try again."))
        }
    }
}
