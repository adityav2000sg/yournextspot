import os
import SwiftUI
import CryptoKit
import FirebaseCore
import FirebaseAuth

// MARK: - "Let friends find me by phone"
// Firebase Phone Auth texts the number a 6-digit code. Firebase is only used to check the number, never to sign in:
// once the code is right, the phone hands Firebase's ID token to our server, which keeps a SHA-256 hash of the
// number (never the number), then signs straight back out of Firebase.

enum PhoneCheck {
    /// Off until texting works inside the app (Firebase falls back to reCAPTCHA here and has nothing to show it on).
    /// The code stays; flip this back once that's fixed. Contacts still match by email meanwhile.
    static let enabled = false
    /// Firebase needs GoogleService-Info.plist in the app. Without it the feature stays hidden.
    static var available: Bool { enabled && FirebaseApp.app() != nil }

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
    /// Every country's calling code, so nobody abroad gets +65 by default.
    static let codes: [String: String] = [
        "AF": "93", "AL": "355", "DZ": "213", "AS": "1", "AD": "376", "AO": "244", "AI": "1", "AG": "1", "AR": "54", "AM": "374",
        "AW": "297", "AU": "61", "AT": "43", "AZ": "994", "BS": "1", "BH": "973", "BD": "880", "BB": "1", "BY": "375", "BE": "32",
        "BZ": "501", "BJ": "229", "BM": "1", "BT": "975", "BO": "591", "BA": "387", "BW": "267", "BR": "55", "IO": "246", "VG": "1",
        "BN": "673", "BG": "359", "BF": "226", "BI": "257", "KH": "855", "CM": "237", "CA": "1", "CV": "238", "KY": "1", "CF": "236",
        "TD": "235", "CL": "56", "CN": "86", "CO": "57", "KM": "269", "CG": "242", "CD": "243", "CK": "682", "CR": "506", "CI": "225",
        "HR": "385", "CU": "53", "CW": "599", "CY": "357", "CZ": "420", "DK": "45", "DJ": "253", "DM": "1", "DO": "1", "EC": "593",
        "EG": "20", "SV": "503", "GQ": "240", "ER": "291", "EE": "372", "SZ": "268", "ET": "251", "FK": "500", "FO": "298", "FJ": "679",
        "FI": "358", "FR": "33", "GF": "594", "PF": "689", "GA": "241", "GM": "220", "GE": "995", "DE": "49", "GH": "233", "GI": "350",
        "GR": "30", "GL": "299", "GD": "1", "GP": "590", "GU": "1", "GT": "502", "GG": "44", "GN": "224", "GW": "245", "GY": "592",
        "HT": "509", "HN": "504", "HK": "852", "HU": "36", "IS": "354", "IN": "91", "ID": "62", "IR": "98", "IQ": "964", "IE": "353",
        "IM": "44", "IL": "972", "IT": "39", "JM": "1", "JP": "81", "JE": "44", "JO": "962", "KZ": "7", "KE": "254", "KI": "686",
        "XK": "383", "KW": "965", "KG": "996", "LA": "856", "LV": "371", "LB": "961", "LS": "266", "LR": "231", "LY": "218", "LI": "423",
        "LT": "370", "LU": "352", "MO": "853", "MG": "261", "MW": "265", "MY": "60", "MV": "960", "ML": "223", "MT": "356", "MH": "692",
        "MQ": "596", "MR": "222", "MU": "230", "YT": "262", "MX": "52", "FM": "691", "MD": "373", "MC": "377", "MN": "976", "ME": "382",
        "MS": "1", "MA": "212", "MZ": "258", "MM": "95", "NA": "264", "NR": "674", "NP": "977", "NL": "31", "NC": "687", "NZ": "64",
        "NI": "505", "NE": "227", "NG": "234", "NU": "683", "KP": "850", "MK": "389", "MP": "1", "NO": "47", "OM": "968", "PK": "92",
        "PW": "680", "PS": "970", "PA": "507", "PG": "675", "PY": "595", "PE": "51", "PH": "63", "PL": "48", "PT": "351", "PR": "1",
        "QA": "974", "RE": "262", "RO": "40", "RU": "7", "RW": "250", "BL": "590", "SH": "290", "KN": "1", "LC": "1", "MF": "590",
        "PM": "508", "VC": "1", "WS": "685", "SM": "378", "ST": "239", "SA": "966", "SN": "221", "RS": "381", "SC": "248", "SL": "232",
        "SG": "65", "SX": "1", "SK": "421", "SI": "386", "SB": "677", "SO": "252", "ZA": "27", "KR": "82", "SS": "211", "ES": "34",
        "LK": "94", "SD": "249", "SR": "597", "SE": "46", "CH": "41", "SY": "963", "TW": "886", "TJ": "992", "TZ": "255", "TH": "66",
        "TL": "670", "TG": "228", "TK": "690", "TO": "676", "TT": "1", "TN": "216", "TR": "90", "TM": "993", "TC": "1", "TV": "688",
        "VI": "1", "UG": "256", "UA": "380", "AE": "971", "GB": "44", "US": "1", "UY": "598", "UZ": "998", "VU": "678", "VA": "39",
        "VE": "58", "VN": "84", "WF": "681", "EH": "212", "YE": "967", "ZM": "260", "ZW": "263",
    ]

    /// Your own country's calling code: from the number you confirmed, else your phone's region.
    static var homeCode: String {
        if let c = UserDefaults.standard.string(forKey: "phone.cc") { return c }
        return codes[Locale.current.region?.identifier ?? ""] ?? "65"
    }

    /// Copied from WhatsApp or an Arabic contact, a number comes with invisible direction marks before its plus.
    private static func plain(_ raw: String) -> String {
        raw.figures.replacingOccurrences(of: "\\p{Cf}", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
    /// "+65 9123 4567", "0065 91234567", "07700 900123" (UK, at home) → E.164. nil if it can't be a phone number.
    static func e164(_ raw: String, defaultCode: String = homeCode) -> String? {
        let t = plain(raw)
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

    /// A contact's number every way it could be meant: people save "971 50 123 4567" with no plus, "+44 (0)7700 900123",
    /// and in America "011 91 …" for abroad. An extra reading can only match somebody who has exactly that number.
    static func readings(_ raw: String, defaultCode: String = homeCode) -> [String] {
        let t = plain(raw.figures.replacingOccurrences(of: "(0)", with: ""))
        var out = [e164(t, defaultCode: defaultCode)].compactMap { $0 }
        let digits = t.filter(\.isNumber)
        if !t.hasPrefix("+"), !digits.hasPrefix("0"), digits.hasPrefix(defaultCode), (10...15).contains(digits.count) { out.append("+" + digits) }
        if defaultCode == "1", !t.hasPrefix("+"), digits.hasPrefix("011"), let abroad = e164("+" + digits.dropFirst(3)) { out.append(abroad) }
        return Array(Set(out)).sorted()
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
    private var cc: String { PhoneNumbers.codes[region] ?? PhoneNumbers.homeCode }
    private var full: String? { PhoneNumbers.e164(number, defaultCode: cc) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(verificationID == nil ? "Let friends find you by phone" : "Enter the code").typo(.title).foregroundStyle(Theme.ink)
                Text(verificationID == nil
                     ? "We'll text you a code once to check the number's yours. Then friends who have you in their contacts can find you on Chili. We keep a scrambled version, never the number."
                     : "We texted a 6-digit code to \(full ?? number).")
                    .font(Typo.body).foregroundStyle(Ember.ink2)

                if verificationID == nil {
                    HStack(spacing: 12) {
                        Menu {
                            MenuItems {
                                Picker("Country", selection: $region) {
                                    ForEach(regions, id: \.self) { r in Text("\(flag(r)) \(name(r)) +\(PhoneNumbers.codes[r] ?? "")").tag(r) }
                                }
                            }
                        } label: {
                            Text("\(flag(region)) +\(cc)").font(Typo.headline).foregroundStyle(Theme.ink)
                                .padding(.horizontal, 12).frame(height: 52)
                                .quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                        }
                        TextField("Mobile number", text: $number)
                            .keyboardType(.phonePad).textContentType(.telephoneNumber).focused($focus)
                            .font(Typo.headline).padding(.horizontal, 16).frame(height: 52)
                            .quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                    }
                    PrimaryButton(title: busy ? String(localized: "Sending…") : String(localized: "Text me a code"), icon: "message") { Task { await send() } }
                        .disabled(busy || full == nil).opacity(busy || full == nil ? 0.5 : 1)
                } else {
                    TextField("123456", text: $code)
                        .keyboardType(.numberPad).textContentType(.oneTimeCode).focused($focus)
                        .typo(.title).multilineTextAlignment(.center).frame(height: 64)
                        .quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                        .onChange(of: code) { _, c in if c.filter(\.isNumber).count == 6 { Task { await confirm() } } }
                    PrimaryButton(title: busy ? String(localized: "Checking…") : String(localized: "Confirm"), icon: "checkmark") { Task { await confirm() } }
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
        .sessionErrors()
    }

    private func send() async {
        guard let full, PhoneCheck.available else { error = String(localized: "Phone checks aren't switched on yet."); return }
        busy = true; error = nil
        defer { busy = false }
        // Ask our server first: it holds the daily SMS allowance.
        do { let _: API.Empty = try await API.call("POST", "/me/phone/start", body: [String: String]()) }
        catch { self.error = error.localizedDescription; return }
        do {
            verificationID = try await PhoneAuthProvider.provider().verifyPhoneNumber(full, uiDelegate: nil)
            focus = true
        } catch {
            let e = error as NSError
            os_log(.error, "Phone verify failed: %{public}@ %d %{public}@", e.domain, e.code, String(describing: e.userInfo))
            self.error = String(localized: "Couldn't text that number. Check it and try again.")
        }
    }

    private func confirm() async {
        guard let id = verificationID, !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        let credential = PhoneAuthProvider.provider().credential(withVerificationID: id, verificationCode: code.figures.filter(\.isNumber))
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
            self.error = String(localized: "That code didn't work. Check it, or send a new one.")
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
                    else {
                        Task {
                            await Store.shared.saving {
                                _ = try await API.call("DELETE", "/me/phone", as: API.Empty.self)
                                PhoneCheck.last4 = nil
                            }
                            await session.refresh()
                        }
                    }
                })) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Let friends find me by phone")
                    if session.user?.phoneVerified == true, let l = PhoneCheck.last4 {
                        Text("Number ending \(l)").font(Typo.caption).foregroundStyle(Ember.ink2)
                    }
                }
            }
            .tint(Ember.ember)
            .sheet(isPresented: $verifying) { PhoneVerifyView() }
        }
    }
}
