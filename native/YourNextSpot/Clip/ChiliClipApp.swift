import SwiftUI
import StoreKit

/// Chili's App Clip: a friend's Showdown link opens one game. Pick a first name, join as a guest, play, and the
/// winner screen offers the full app. No logging, saving or Passport here.
@main
struct ChiliClipApp: App {
    init() { BrandFonts.register() }
    var body: some Scene {
        WindowGroup {
            ClipRoot()
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .environmentObject(Store.shared)
                .environmentObject(Session.shared)
                .environmentObject(Connectivity.shared)
                .environmentObject(Showdown.shared)
                .tint(Theme.primaryText)
                // Follows the phone: Ember Night or Ember Light.
        }
    }
}

struct ClipRoot: View {
    @EnvironmentObject var sd: Showdown
    @State private var code = ""
    @State private var name = ""
    @State private var getChili = false
    @FocusState private var typing: Bool

    private var cleanCode: String { code.uppercased().filter { $0.isLetter || $0.isNumber } }
    private var ready: Bool { cleanCode.count == Showdown.codeLength && !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            if sd.room != nil {
                ShowdownView().transition(.opacity)
            } else {
                join.transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: sd.room == nil)
        .onAppear { if name.isEmpty { name = sd.savedName } }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { a in if let u = a.webpageURL { take(u) } }
        .onOpenURL { take($0) }
        .appStoreOverlay(isPresented: $getChili) { SKOverlay.AppClipConfiguration(position: .bottom) }
    }

    /// https://…/showdown/CODE
    private func take(_ url: URL) {
        let parts = url.pathComponents
        if let i = parts.firstIndex(of: "showdown"), i + 1 < parts.count { code = parts[i + 1] }
    }

    private var join: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer(minLength: 20)
            Image("Logo").resizable().scaledToFill().frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text("You're invited to a Showdown").font(Typo.display(34)).foregroundStyle(Theme.ink)
                Text("Swipe through the spots, vote in the finals, and the group lands on one place.")
                    .font(Typo.body).foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                if code.isEmpty || cleanCode.count != Showdown.codeLength {
                    field("Game code", text: $code).textInputAutocapitalization(.characters)
                }
                field("Your first name", text: $name).textContentType(.givenName).focused($typing)
            }
            Button {
                typing = false
                sd.savedName = name.trimmingCharacters(in: .whitespaces)
                Task { await sd.join(cleanCode) }
            } label: {
                Group {
                    if sd.busy { ProgressView().tint(.white) } else { Text(cleanCode.count == Showdown.codeLength ? "Join game \(cleanCode)" : "Join the game") }
                }
                .font(Typo.headline).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Theme.primary.opacity(ready ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(!ready || sd.busy)
            Spacer()
            Button { getChili = true } label: {
                Text("Get the full Chili app").font(Typo.secondary).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(.horizontal, 24)
        .alert("Hmm", isPresented: Binding(get: { sd.error != nil && sd.room == nil }, set: { if !$0 { sd.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(sd.error ?? "") }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .font(Typo.headline).autocorrectionDisabled()
            .padding(.horizontal, 16).frame(minHeight: 52)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
