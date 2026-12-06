import SwiftUI
import CryptoKit
import FirebaseCore
import FirebaseAuth

// MARK: - "Let friends find me by phone"
// Firebase Phone Auth texts the number a 6-digit code. Firebase is only used to check the number, never to sign in:
// once the code is right, the phone hands Firebase's ID token to our server, which keeps a SHA-256 hash of the
// number (never the number), then signs straight back out of Firebase.

enum PhoneCheck {
    /// Firebase needs GoogleService-Info.plist in the app. Without it the feature stays hidden.
    static var available: Bool { FirebaseApp.app() != nil }

    static func configure() {
        guard FirebaseApp.app() == nil, Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else { return }
        FirebaseApp.configure()
    }

    /// The reCAPTCHA fallback (when silent push isn't available) comes back through a URL.
    static func handle(_ url: URL) -> Bool { available && Auth.auth().canHandle(url) }

    static var last4: String? {
        get { UserDefaults.standard.string(forKey: "phone.last4") }
        set { UserDefaults.standard.set(newValue, forKey: "phone.last4") }
    }
}

/// Phone numbers in a form every phone agrees on (E.164: +6591234567), and their hashes.
enum PhoneNumbers {
    static let codes: [String: String] = [
        "SG": "65", "GB": "44", "US": "1", "CA": "1", "IN": "91", "AE": "971", "AU": "61", "NZ": "64", "MY": "60",
        "ID": "62", "HK": "852", "IE": "353", "FR": "33", "DE": "49", "ES": "34", "IT": "39", "NL": "31", "PT": "351",
        "CH": "41", "BE": "32", "SE": "46", "NO": "47", "DK": "45", "JP": "81", "KR": "82", "CN": "86", "TW": "886",
        "TH": "66", "PH": "63", "VN": "84", "SA": "966", "QA": "974", "KW": "965", "BH": "973", "OM": "968", "PK": "92",
        "BD": "880", "LK": "94", "NP": "977", "ZA": "27", "NG": "234", "KE": "254", "EG": "20", "TR": "90", "MX": "52",
        "BR": "55", "AR": "54",
    ]

    /// Your own country's calling code: from the number you confirmed, else your phone's region.
    static var homeCode: String {
        if let c = UserDefaults.standard.string(forKey: "phone.cc") { return c }
        return codes[Locale.current.region?.identifier ?? "SG"] ?? "65"
    }

    /// "+65 9123 4567", "0065 91234567", "07700 900123" (UK, at home) → E.164. nil if it can't be a phone number.
    static func e164(_ raw: String, defaultCode: String = homeCode) -> String? {
        let t = raw.trimmingCharacters(in: .whitespaces)
        var digits = t.filter(\.isNumber)
        if t.hasPrefix("+") { /* already international */ }
        else if digits.hasPrefix("00") { digits.removeFirst(2) }
        else {
            if digits.hasPrefix("0") { digits.removeFirst() }   // trunk prefix, e.g. UK 07…
            digits = defaultCode + digits
        }
        guard (8...15).contains(digits.count) else { return nil }
        return "+" + digits
    }

    static func hash(_ e164: String) -> String {
        SHA256.hash(data: Data(e164.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

struct PhoneVerifyView: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var region = Locale.current.region?.identifier ?? "SG"
    @State private var number = ""
    @State private var code = ""
    @State private var verificationID: String?
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Bool

    private var regions: [String] { PhoneNumbers.codes.keys.sorted { name($0) < name($1) } }
    private func name(_ r: String) -> String { Locale.current.localizedString(forRegionCode: r) ?? r }
    private func flag(_ r: String) -> String { r.unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map(String.init).joined() }
    private var cc: String { PhoneNumbers.codes[region] ?? "65" }
    private var full: String? { PhoneNumbers.e164(number, defaultCode: cc) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text(verificationID == nil ? "Let friends find you by phone" : "Enter the code").font(Typo.display(28)).foregroundStyle(Theme.ink)
                Text(verificationID == nil
                     ? "We'll text you a code once to check the number's yours. Then friends who have you in their contacts can find you on Chili. We keep a scrambled version, never the number."
                     : "We texted a 6-digit code to \(full ?? number).")
                    .font(Typo.body).foregroundStyle(.secondary)

                if verificationID == nil {
                    HStack(spacing: 10) {
                        Menu {
                            Picker("Country", selection: $region) {
                                ForEach(regions, id: \.self) { r in Text("\(flag(r)) \(name(r)) +\(PhoneNumbers.codes[r] ?? "")").tag(r) }
                            }
                        } label: {
                            Text("\(flag(region)) +\(cc)").font(Typo.headline).foregroundStyle(Theme.ink)
                                .padding(.horizontal, 12).frame(height: 52)
                                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        TextField("Mobile number", text: $number)
                            .keyboardType(.phonePad).textContentType(.telephoneNumber).focused($focus)
                            .font(Typo.headline).padding(.horizontal, 14).frame(height: 52)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    PrimaryButton(title: busy ? "Sending…" : "Text me a code", icon: "message") { Task { await send() } }
                        .disabled(busy || full == nil).opacity(busy || full == nil ? 0.5 : 1)
                } else {
                    TextField("123456", text: $code)
                        .keyboardType(.numberPad).textContentType(.oneTimeCode).focused($focus)
                        .font(Typo.display(30)).multilineTextAlignment(.center).frame(height: 64)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .onChange(of: code) { _, c in if c.filter(\.isNumber).count == 6 { Task { await confirm() } } }
                    PrimaryButton(title: busy ? "Checking…" : "Confirm", icon: "checkmark") { Task { await confirm() } }
                        .disabled(busy || code.filter(\.isNumber).count != 6).opacity(busy || code.filter(\.isNumber).count != 6 ? 0.5 : 1)
                    Button("Use a different number") { verificationID = nil; code = "" }
                        .font(Typo.caption).tint(Theme.primaryText)
                }
                if let error { Text(error).font(Typo.secondary).foregroundStyle(.red) }
                Spacer()
            }
            .padding(Theme.margin)
            .background(Theme.ground.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { focus = true }
        }
    }

    private func send() async {
        guard let full, PhoneCheck.available else { error = "Phone checks aren't switched on yet."; return }
        busy = true; error = nil
        defer { busy = false }
        // Ask our server first: it holds the daily SMS allowance.
        do { let _: API.Empty = try await API.call("POST", "/me/phone/start", body: [String: String]()) }
        catch { self.error = error.localizedDescription; return }
        do {
            verificationID = try await PhoneAuthProvider.provider().verifyPhoneNumber(full, uiDelegate: nil)
            focus = true
        } catch {
            self.error = "Couldn't text that number. Check it and try again."
        }
    }

    private func confirm() async {
        guard let id = verificationID, !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        let credential = PhoneAuthProvider.provider().credential(withVerificationID: id, verificationCode: code.filter(\.isNumber))
        do {
            let result = try await Auth.auth().signIn(with: credential)
            let token = try await result.user.getIDToken()
            struct Body: Encodable { let idToken: String }
            struct R: Decodable { let last4: String? }
            let r: R = try await API.call("POST", "/me/phone", body: Body(idToken: token))
            // Firebase was only for the check: don't stay signed in to it.
            try? Auth.auth().signOut()
            PhoneCheck.last4 = r.last4
            UserDefaults.standard.set(cc, forKey: "phone.cc")
            await session.refresh()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        } catch {
            try? Auth.auth().signOut()
            self.error = "That code didn't work. Check it, or send a new one."
        }
    }
}

/// Profile's row: off, or on with the last four digits.
struct PhoneFindRow: View {
    @EnvironmentObject var session: Session
    @State private var verifying = false
    var body: some View {
        if PhoneCheck.available {
            Toggle(isOn: Binding(
                get: { session.user?.phoneVerified ?? false },
                set: { on in
                    if on { verifying = true }
                    else { Task { _ = try? await API.call("DELETE", "/me/phone", as: API.Empty.self); PhoneCheck.last4 = nil; await session.refresh() } }
                })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Let friends find me by phone")
                    if session.user?.phoneVerified == true, let l = PhoneCheck.last4 {
                        Text("Number ending \(l)").font(Typo.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .tint(Theme.primary)
            .sheet(isPresented: $verifying) { PhoneVerifyView() }
        }
    }
}
