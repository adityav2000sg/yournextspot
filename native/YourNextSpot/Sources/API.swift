import Foundation
import Security
import Network
import AuthenticationServices
import CryptoKit
import UIKit
import UserNotifications

// MARK: - Configuration

enum AppConfig {
    /// The Railway API origin. Override at launch with `-api https://…` for testing.
    static var apiBase: URL {
        if let s = Launch.value("-api"), let u = URL(string: s) { return u }
        return URL(string: "https://server-production-86e3bd3e.up.railway.app")!
    }
    /// Google iOS OAuth client ID (from Google Cloud Console). Empty hides the Google button.
    static let googleClientID = "592380280028-hpph48buifrsj7k92iu0hdknbocu1vaq.apps.googleusercontent.com"
    /// Demo mode: sample data, no network. Used for screenshots and for browsing before sign-in.
    static var demo: Bool { Launch.has("-demo") }
}

// MARK: - Keychain (the session token lives here, never in UserDefaults)

enum Keychain {
    private static let service = "com.yournextspot.app.session"
    static func set(_ value: String?, for key: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service, kSecAttrAccount as String: key]
        #if !APPCLIP
        // The card inside other apps sends with the same sign-in, and loses it at the same moment.
        if key == "token" { ShareAccess.set(value) }
        #endif
        SecItemDelete(base as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}

// MARK: - Network status

@MainActor
final class Connectivity: ObservableObject {
    static let shared = Connectivity()
    @Published private(set) var online = true
    private let monitor = NWPathMonitor()
    private init() {
        monitor.pathUpdateHandler = { path in
            Task { @MainActor in
                let was = Connectivity.shared.online
                Connectivity.shared.online = path.status == .satisfied && !Launch.has("-offline")
                if !was && path.status == .satisfied {
                    await SignOutQueue.flush(); await Store.shared.flush(); await Chats.shared.flush()
                    await Session.shared.refreshIfHalf()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "connectivity"))
    }
}

// MARK: - API client

enum APIError: LocalizedError {
    case offline, unauthorized, server(String), decoding
    /// What a 5xx says: worth trying again, unlike a refusal with the server's own reason.
    static let busy = String(localized: "Something went wrong on our side. Please try again in a few minutes.")
    /// Trying the same thing again might work: no connection, the server busy, or an answer we couldn't read.
    var retryable: Bool {
        switch self {
        case .offline, .decoding: true
        case .server(let m): m == Self.busy
        case .unauthorized: false
        }
    }
    var errorDescription: String? {
        switch self {
        // Only visits, lists and chat messages wait and send themselves, and they never show this. Everything else is lost when
        // it fails: "We'll sync when you're back" was under "I've paid", and nothing was ever sent.
        case .offline: String(localized: "No connection. Try again when you're back online.")
        case .unauthorized: String(localized: "You've been signed out. Sign in again to keep syncing.")
        // The server writes its refusals in English: here in the phone's language, for the ones we have.
        case .server(let m): loc(m)
        case .decoding: String(localized: "Something went wrong on our side. Try again in a moment.")
        }
    }
}

/// The server's error body: {"error": "…"}.
private struct ServerFailure: Decodable { let error: String? }

struct API {
    static var token: String? { Keychain.get("token") }

    static func call<T: Decodable>(_ method: String, _ path: String, body: (any Encodable)? = nil,
                                   query: [String: String] = [:], timeout: TimeInterval = 20, as: T.Type = T.self) async throws -> T {
        let (data, status) = try await raw(method, path, body: body, query: query, timeout: timeout)
        guard (200..<300).contains(status) else {
            let msg = (try? JSONDecoder().decode(ServerFailure.self, from: data))?.error
            throw APIError.server(status >= 500 ? APIError.busy : (msg ?? String(localized: "That didn't work. Try again.")))
        }
        if T.self == Empty.self { return Empty() as! T }
        do { return try JSONDecoder.api.decode(T.self, from: data) } catch { throw APIError.decoding }
    }

    /// For the sync queue: the status code, so it can tell "try again later" (5xx, 429) from "the server won't take
    /// this" (4xx). Throws only when our server didn't answer at all, or for a 401.
    static func send(_ method: String, _ path: String, body: (any Encodable)? = nil) async throws -> Int {
        let (data, status) = try await raw(method, path, body: body, query: [:])
        // A success that isn't JSON from us isn't a save (a 204 has no body at all).
        if (200..<300).contains(status), !data.isEmpty, (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) == nil {
            throw APIError.offline
        }
        return status
    }

    /// `send`, with what the server said back.
    static func sendReading(_ method: String, _ path: String, body: (any Encodable)? = nil, query: [String: String] = [:]) async throws -> (Int, Data) {
        let (data, status) = try await raw(method, path, body: body, query: query)
        if (200..<300).contains(status), !data.isEmpty, (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) == nil {
            throw APIError.offline
        }
        return (status, data)
    }

    /// The language Chili is showing, which isn't always the phone's: the server writes vote lines in it.
    private static let language = Bundle.main.preferredLocalizations.first ?? "en"

    #if DEBUG
    private static let started = Date.now
    /// Testing: `-noSignal 20` is a phone that reaches nobody for its first 20 seconds.
    private static var noSignal: Bool {
        let s = UserDefaults.standard.double(forKey: "noSignal")
        return s > 0 && Date.now.timeIntervalSince(started) < s
    }
    #else
    private static let noSignal = false
    #endif

    /// The request, sent. Anything that isn't our server answering counts as offline: no connection, a timeout,
    /// a failed secure connection, or a hotel or airport wifi sign-in page that grabbed the request. So nothing
    /// that page says is ever taken as the server saving a change.
    private static func raw(_ method: String, _ path: String, body: (any Encodable)?, query: [String: String], timeout: TimeInterval = 20) async throws -> (Data, Int) {
        var comps = URLComponents(url: AppConfig.apiBase.appendingPathComponent("api/native" + path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var req = URLRequest(url: comps.url!, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(language, forHTTPHeaderField: "Accept-Language")
        // Whether chats and crew links are open where this phone is.
        if path.hasPrefix("/chats") || path.hasPrefix("/crew") {
            if let c = ChatCountry.known { req.setValue(c, forHTTPHeaderField: "X-Store-Country") }
            req.setValue(ChatCountry.clock, forHTTPHeaderField: "X-Time-Zone")
        }
        let sent = token
        if let sent { req.setValue("Bearer \(sent)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder.api.encode(AnyEncodable(body))
        }
        if noSignal { throw APIError.offline }
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch { throw APIError.offline }
        guard let http = resp as? HTTPURLResponse, http.url?.host == AppConfig.apiBase.host else { throw APIError.offline }
        if http.statusCode == 401 {
            let said = (try? JSONDecoder().decode(ServerFailure.self, from: data))?.error
            // A wrong phone code or a sign-in that couldn't be checked is a 401 too, with its own words: you're still signed in.
            if let said, !signedOutAnswers.contains(said) { throw APIError.server(said) }
            if let sent { await Session.shared.signedOutByServer(token: sent) }
            throw APIError.unauthorized
        }
        return (data, http.statusCode)
    }

    /// What our server says when a sign-in no longer counts (requireAuth in server/src/lib/auth.ts, and a deleted account).
    private static let signedOutAnswers: Set<String> = ["Signed out.", "Not signed in.", "Account not found."]

    struct Empty: Decodable {}

    /// Raw bytes from an authorised GET, e.g. a profile photo.
    /// The query goes in on its own: a "?" in the path would be escaped, and the server wouldn't know the address.
    static func data(_ path: String, query: [URLQueryItem] = []) async throws -> Data {
        let url = AppConfig.apiBase.appendingPathComponent("api/native" + path)
        var req = URLRequest(url: query.isEmpty ? url : url.appending(queryItems: query), timeoutInterval: 20)
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw APIError.server(String(localized: "Not found")) }
        return data
    }
}

struct AnyEncodable: Encodable {
    let value: any Encodable
    init(_ v: any Encodable) { value = v }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}

extension JSONDecoder {
    static let api: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = f.date(from: s) { return date }
            f.formatOptions = [.withInternetDateTime]
            if let date = f.date(from: s) { return date }
            throw DecodingError.dataCorruptedError(in: try dec.singleValueContainer(), debugDescription: "bad date \(s)")
        }
        return d
    }()
}

extension JSONEncoder {
    static let api: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
}

// MARK: - Session (who is signed in)

struct MeUser: Codable, Equatable {
    var id: String
    var email: String?
    var displayName: String?
    var inviteCode: String?
    var inviteUrl: String?
    var shareVisits: Bool
    /// Friends can find you by your (text-checked) phone number.
    var phoneVerified: Bool?
    var homeCity: String?
    var avatarVersion: Int64?
    /// Editors can hand-pick venue cover photos for everyone.
    var admin: Bool?
    /// Your top ten spots on a public web page, names and areas only. Off unless you turn it on.
    var publicList: Bool?
    var publicListUrl: String?
    /// What friends see of a visit beyond the verdict and note. All off unless you turn them on.
    var sharePhotos: Bool?
    /// Public: friends see your visit photos and can open your friends list. Private: neither, only how many friends
    /// you have. Choosing one sets sharePhotos to match, but an older app's photos switch moves sharePhotos alone, so
    /// the two can differ: what's said about photos goes by sharePhotos. nil from an older server.
    var publicProfile: Bool?
    /// "public" or "private", the way Instagram's are. nil: not chosen yet, so only friends see anything.
    var account: String?
    /// Following is on. nil or false: friends only, as before.
    var follows: Bool?
    /// Setup ends with sharing the places you named (ShareThree.swift). nil or false: it doesn't.
    var shareThree: Bool?
    var followerCount: Int?
    var followingCount: Int?
    var isPublic: Bool { publicProfile ?? sharePhotos ?? false }
    var photosShown: Bool { sharePhotos ?? false }
    var shareCompany: Bool?
    var shareSpend: Bool?
    /// "Hear when you and a friend want the same place?" nil: not asked yet, so lists stay private.
    var tellMatches: Bool?
    /// The server has that setting. nil from an older one: then nobody is asked.
    var asksMatches: Bool?
    /// On friends' leaderboards (counts only). nil from a server that doesn't have boards yet: treated as on.
    var leaderboards: Bool?
    /// The server's AI extras (Gemini) are on. Off unless it says so: then the app hides what only they can do.
    var ai: Bool?
    /// Set by the server when versions older than this must update to keep working.
    var minVersion: String?
    /// The Pro card on Home: off, or in other words. nil: on, in its own.
    var proBanner: ProBannerSetting?
    /// The account was made before free had limits (FreeRules). nil from an older server.
    var early: Bool?
    /// The country their free trip went to. nil: not made yet, or an older server.
    var tripCountry: String?
    /// Changes made to the free trip. Nil from a server that doesn't count them yet.
    var tripChanges: Int?
    /// The ways in to this account: apple, google, email. nil from a server that doesn't say yet.
    var signIns: [String]?
    /// What Chili has to tell you: something of yours was taken down, or your account can't share. Only GET /me says.
    var notices: [Notice]?
    struct Notice: Codable, Equatable, Identifiable { var id: String; var title: String; var text: String }
    /// The order you joined in. Kept, not shown (memberNumberText). nil from an older server.
    var memberNo: Int?
    /// What people can find you by, when you've picked one.
    var username: String?
    /// Confirmed on "yours for good". A name saved in 1.3.5, which never said so, can still be changed until then.
    var usernameLocked: Bool?
    var hasFinalUsername: Bool { username != nil && usernameLocked == true }
    /// Chili's founder: every invite perk is theirs.
    var founder: Bool?
    /// Set for the people with First Edition, else nil. It has no number and no limit.
    var edition: String?
    /// First Edition and the free Pro with it are still to be opened (GoingPro.swift): once per person, on any phone.
    var gift: Bool?
    /// How often Chili may bring up Pro when it opens: 1 every time, 5 every fifth, 0 never. nil: every time.
    var proAskEvery: Int?
    /// Photos from places' own websites may be shown. Only true turns them on (PlaceImages.sites).
    var sitePhotos: Bool?
    /// Not in these countries, as "AE".
    var sitePhotosNotIn: [String]?
    /// People who joined Chili through you.
    var invitedCount: Int?
    /// How many times a friend has loved a spot they first saw on yours.
    var ledCount: Int?
    /// What you don't eat or drink (vegetarian, vegan, halal, kosher, no-pork, no-alcohol, gluten-free).
    var dietary: [String]?
    /// Chili Pro on this account, from any phone. nil from a server that doesn't know about it.
    var pro: Bool?
    /// The finish on the Wallet card: another type's key, or nil for your type's own.
    var cardFinish: String?
}

/// What goes with a sign-in: whether they're 16 or over, and how we know: Apple's answer ("apple") or the line by the
/// buttons ("said"). Never an age. The server refuses only a new account, so somebody who has one gets in whatever this says.
struct AgeSaid: Encodable {
    let over16: Bool, how: String
    static var now: AgeSaid {
        #if APPCLIP
        AgeSaid(over16: true, how: "said")
        #else
        switch AgeBand.known {
        case .under13?, .from13?: AgeSaid(over16: false, how: "apple")
        case .from16?, .adult?: AgeSaid(over16: true, how: "apple")
        case nil: AgeSaid(over16: true, how: "said")
        }
        #endif
    }
}

struct AuthResponse: Decodable { let token: String; let user: MeUser }

@MainActor
final class Session: NSObject, ObservableObject {
    static let shared = Session()
    @Published var user: MeUser? {
        didSet {
            PersonColour.me = user?.id
            #if !APPCLIP
            if user != nil { UserDefaults.standard.set(true, forKey: AgeBand.hadAccount) }
            #endif
            UserDefaults.standard.set(user?.sitePhotos == true, forKey: PlaceImages.sitesKey)
            UserDefaults.standard.set(user?.sitePhotosNotIn ?? [], forKey: PlaceImages.sitesNotIn)
        }
    }
    @Published var busy = false
    @Published var error: String?
    /// They said they had an account, there was none, and Apple says they're under 16: the server made no new one.
    @Published var tooYoung = false
    /// The Google sign-in sheet is up: a second tap mustn't open another.
    private var googleOpen = false

    var signedIn: Bool { user != nil || AppConfig.demo }

    /// "No. 0001", for share cards: only Chili's founder has a number that shows. Everyone's joining number stays on the
    /// server (memberNo), but nobody else is numbered.
    var memberNumberText: String? {
        #if DEBUG
        if let n = Launch.value("-memberNo").flatMap(Int.init) { return Self.memberNumber(n) }
        #endif
        guard let user, user.founder == true, user.memberNo == 1 else { return nil }
        return Self.memberNumber(1)
    }

    static func memberNumber(_ n: Int) -> String { "No. " + String(format: "%04d", n) }

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: "me"), let u = try? JSONDecoder().decode(MeUser.self, from: data), API.token != nil {
            user = u
            Store.shared.claim(u.id)
        }
        // A reinstall keeps the Keychain's sign-in but forgets who it was: refresh() on launch asks the server.
    }

    private func adopt(_ r: AuthResponse) async {
        // Someone else's data on this phone? Put their unsynced changes aside for them and start this account clean.
        if let previous = Store.shared.owner, previous != r.user.id { LocalData.wipeAccount(parkFor: previous) }
        Keychain.set(r.token, for: "token")
        Store.shared.adopt(owner: r.user.id)
        save(r.user)
        // What you said in onboarding goes up now; otherwise your account's copy comes down.
        Dietary.shared.adopt(r.user)
        await Store.shared.pullEverything()
        // A sign-in's answer leaves out who joined through you (your perks), so the whole profile is asked for too.
        Task { await refresh() }
    }

    func save(_ new: MeUser?) {
        var u = new
        // Only GET /me counts these. The answer to a changed setting leaves them out: the ones we have stay.
        if let was = user, was.id == u?.id {
            if u?.invitedCount == nil { u?.invitedCount = was.invitedCount }
            if u?.ledCount == nil { u?.ledCount = was.ledCount }
            if u?.signIns == nil { u?.signIns = was.signIns }
            if u?.notices == nil { u?.notices = was.notices }
            if u?.followerCount == nil { u?.followerCount = was.followerCount }
            if u?.followingCount == nil { u?.followingCount = was.followingCount }
        }
        user = u
        // The founder's card starts in the Scoville finish. Another can be picked under Card finish.
        if u?.founder == true, u?.edition == nil, UserDefaults.standard.object(forKey: InviteLadder.finishKey) == nil {
            UserDefaults.standard.set("scoville", forKey: InviteLadder.finishKey)
        }
        // First Edition people start in First Edition. Before they could choose, the line above had put Scoville on their
        // phones too, hidden under First Edition: that one is cleared, once. Scoville picked from now on stays.
        if u?.edition != nil, !UserDefaults.standard.bool(forKey: "card.firstStart") {
            UserDefaults.standard.set(true, forKey: "card.firstStart")
            if CardWear.choice == "scoville" { UserDefaults.standard.set("", forKey: InviteLadder.finishKey) }
        }
        UserDefaults.standard.set(u.flatMap { try? JSONEncoder().encode($0) }, forKey: "me")
        Pro.shared.accountSaid(u)
        #if !APPCLIP
        if let id = u?.id { BuiltTrips.shared.back(for: id); GuideStore.shared.back(for: id); Tables.shared.back(for: id) }
        #endif
        if let id = u?.id {
            TripPlans.shared.back(for: id); Parked.tasteBack(for: id)
            UnnamedLogs.shared.back(for: id); RateQueue.shared.back(for: id); Chats.shared.back(for: id)
        }
    }

    /// Signed in, and the connection went before the whole profile came (your perks are in it): asked for again.
    func refreshIfHalf() async { if let user, user.invitedCount == nil { await refresh() } }

    func refresh() async {
        guard API.token != nil else { return }
        do {
            // A week-old sign-in comes back renewed, so nobody who keeps using Chili gets signed out by the clock.
            struct R: Decodable { let user: MeUser; let token: String? }
            let r: R = try await API.call("GET", "/me")
            if let t = r.token, !t.isEmpty { Keychain.set(t, for: "token") }
            if let o = Store.shared.owner, o != r.user.id { LocalData.wipeAccount(parkFor: o) }
            Store.shared.claim(r.user.id)
            save(r.user)
            Dietary.shared.adopt(r.user)
        } catch {}   // a sign-in that no longer counts has already been signed out (API.raw)
    }

    // Apple
    func handleApple(_ result: Result<ASAuthorization, Error>) async {
        guard case .success(let auth) = result,
              let cred = auth.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = cred.identityToken, let token = String(data: tokenData, encoding: .utf8) else {
            if case .failure(let e) = result, (e as? ASAuthorizationError)?.code == .canceled { return }
            error = String(localized: "Apple sign-in didn't finish. Try again.")
            return
        }
        let name = [cred.fullName?.givenName, cred.fullName?.familyName].compactMap { $0 }.joined(separator: " ")
        // Apple's one-time code lets the server unlink Sign in with Apple if you ever delete your account.
        let code = cred.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        struct Body: Encodable { let identityToken: String; let fullName: String?; let authorizationCode: String?; let age: AgeSaid }
        await run { try await API.call("POST", "/auth/apple", body: Body(identityToken: token, fullName: name.isEmpty ? nil : name, authorizationCode: code, age: .now)) }
    }

    // Google, via the system web sheet with PKCE (no SDK needed)
    func signInWithGoogle() async {
        #if DEBUG
        // UI tests: "Continue with Google" signs in as a made-up person on a server on this Mac, never the real one.
        if let n = Launch.value("-localSignIn"), ["localhost", "127.0.0.1"].contains(AppConfig.apiBase.host() ?? "") {
            struct Body: Encodable { let name: String; let age: AgeSaid }
            await run { try await API.call("POST", "/auth/dev", body: Body(name: n, age: .now)) }
            return
        }
        #endif
        do {
            guard let idToken = try await googleIDToken() else { return }
            struct Body: Encodable { let idToken: String; let age: AgeSaid }
            await run { try await API.call("POST", "/auth/google", body: Body(idToken: idToken, age: .now)) }
        } catch {
            self.error = String(localized: "Google sign-in didn't finish. Try again.")
        }
    }

    /// Google's ID token for whoever signs in on the web sheet. nil when they cancel (or a sheet is already up);
    /// throws when Google didn't finish. Used to sign in and to link Google to this account.
    func googleIDToken() async throws -> String? {
        let clientID = AppConfig.googleClientID
        guard !clientID.isEmpty, !googleOpen else { return nil }
        googleOpen = true; defer { googleOpen = false }
        let scheme = "com.googleusercontent.apps." + clientID.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        let redirect = "\(scheme):/oauth2redirect"
        let verifier = Data((0..<32).map { _ in UInt8.random(in: 0...255) }).base64URL
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [.init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect),
                        .init(name: "response_type", value: "code"), .init(name: "scope", value: "openid email profile"),
                        .init(name: "code_challenge", value: challenge), .init(name: "code_challenge_method", value: "S256")]
        let callback: URL
        do {
            callback = try await withCheckedThrowingContinuation { cont in
                let s = ASWebAuthenticationSession(url: c.url!, callbackURLScheme: scheme) { url, err in
                    if let url { cont.resume(returning: url) } else { cont.resume(throwing: err ?? APIError.server("Cancelled")) }
                }
                s.presentationContextProvider = self
                s.start()
            }
        } catch {
            if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { return nil }
            throw error
        }
        guard let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value else { return nil }
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = ["code": code, "client_id": clientID, "redirect_uri": redirect, "grant_type": "authorization_code", "code_verifier": verifier]
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")" }.joined(separator: "&").data(using: .utf8)
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let idToken = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["id_token"] as? String else {
            throw APIError.server(String(localized: "Google sign-in didn't finish. Try again."))
        }
        return idToken
    }

    /// Read. If this doesn't get there it comes up again next time, which is better than never having been told.
    func sawNotice(_ id: String) {
        guard var u = user else { return }
        u.notices = u.notices?.filter { $0.id != id }
        save(u)
        guard !AppConfig.demo else { return }
        Task { _ = try? await API.send("POST", "/me/notices/\(id)/seen") }
    }

    // Linking another sign-in (S4): POST /me/link {provider, idToken} -> {signIns}

    /// Links Apple or Google to the signed-in account and keeps the answer. Throws the server's own words
    /// (already someone else's Chili, couldn't verify, not switched on) for the page to show inline.
    func link(provider: String, idToken: String) async throws {
        struct Body: Encodable { let provider: String; let idToken: String }
        struct R: Decodable { let signIns: [String] }
        let r: R = try await API.call("POST", "/me/link", body: Body(provider: provider, idToken: idToken))
        if var u = user { u.signIns = r.signIns; save(u) }
    }

    private func run(_ call: () async throws -> AuthResponse) async {
        busy = true; error = nil; tooYoung = false
        defer { busy = false }
        do { await adopt(try await call()) } catch {
            // Said where the buttons are: a sign-in sheet can be over the page that shows errors.
            if !AgeSaid.now.over16, case APIError.server(let m)? = error as? APIError, m.hasPrefix("Accounts are for people aged 16") { tooYoung = true }
            else { self.error = error.localizedDescription }
        }
    }

    func update(displayName: String? = nil, shareVisits: Bool? = nil, publicList: Bool? = nil,
                publicProfile: Bool? = nil, shareCompany: Bool? = nil, shareSpend: Bool? = nil, leaderboards: Bool? = nil, account: String? = nil, tellMatches: Bool? = nil) async {
        struct Body: Encodable {
            let displayName: String?; let shareVisits: Bool?; let publicList: Bool?
            let publicProfile: Bool?; let shareCompany: Bool?; let shareSpend: Bool?; let leaderboards: Bool?
            let account: String?; let tellMatches: Bool?
        }
        struct R: Decodable { let user: MeUser }
        // Show the switch moved straight away; the server's answer settles it.
        let before = user
        if var u = user {
            if let publicProfile { u.publicProfile = publicProfile; u.sharePhotos = publicProfile }
            if let shareCompany { u.shareCompany = shareCompany }
            if let shareSpend { u.shareSpend = shareSpend }
            if let leaderboards { u.leaderboards = leaderboards }
            if let account { u.account = account }
            if let tellMatches { u.tellMatches = tellMatches }
            save(u)
        }
        let body = Body(displayName: displayName, shareVisits: shareVisits, publicList: publicList,
                        publicProfile: publicProfile, shareCompany: shareCompany, shareSpend: shareSpend, leaderboards: leaderboards, account: account, tellMatches: tellMatches)
        let ok = await Store.shared.saving {
            let r: R = try await API.call("PATCH", "/me", body: body)
            self.save(r.user)
        }
        // Didn't land: the switch goes back to where the account has it (Retry on the toast sends it again).
        if !ok, let before, user?.id == before.id { save(before) }
    }

    /// Shrinks the photo to a 400 px square JPEG and saves it to the account.
    func setAvatar(_ image: UIImage?) async {
        struct Body: Encodable { let jpeg: String }
        struct R: Decodable { let user: MeUser }
        do {
            if let image, let jpeg = AvatarStore.squareJPEG(image) {
                let r: R = try await API.call("PUT", "/me/avatar", body: Body(jpeg: jpeg.base64EncodedString()))
                if let id = user?.id { AvatarStore.shared.put(jpeg, for: id, version: r.user.avatarVersion) }
                save(r.user)
            } else {
                let r: R = try await API.call("DELETE", "/me/avatar")
                save(r.user)
            }
        } catch let e as APIError where e.retryable {
            Store.shared.couldntSave { await self.setAvatar(image); return self.error == nil && Store.shared.retryOffer == nil }
        } catch { self.error = error.localizedDescription }
    }

    /// Changes that hadn't synced yet are put aside for this account (not deleted) and come back when it signs in again.
    /// `cancel`: tell the server this sign-in is over, so a copy of it is worth nothing. Not when the server ended it.
    func signOut(keepUnsynced: Bool = true, cancel: Bool = true) {
        let id = user?.id ?? Store.shared.owner
        if cancel, let t = API.token { SignOutQueue.add(t) }
        Push.stopped()
        // A visit's link this person opened with no signal is theirs, not the next account's.
        UserDefaults.standard.removeObject(forKey: "outing.waiting")
        Keychain.set(nil, for: "token")
        save(nil)
        Dietary.shared.forget()
        LocalData.wipeAccount(parkFor: keepUnsynced ? id : nil)
    }

    /// The server says this sign-in is over: signed out of every device from another phone, or the account is gone.
    /// Only if it's still the one in use: an answer to an older one (this phone has just been given a new one) is ignored.
    func signedOutByServer(token: String) {
        guard !replacingToken, token == API.token else { return }
        signOut(cancel: false)
        Store.shared.banner = APIError.unauthorized.errorDescription
    }
    private var replacingToken = false

    /// Every other phone and tablet is signed out on its next call to the server; this one gets a new sign-in.
    func signOutEverywhere() async -> Bool {
        struct R: Decodable { let token: String }
        guard API.token != nil, !replacingToken else { return false }
        replacingToken = true
        defer { replacingToken = false }
        do {
            let r: R = try await API.call("POST", "/auth/sign-out-everywhere")
            Keychain.set(r.token, for: "token")
            save(user)              // the Watch is sent the new sign-in too
            await Push.upload()     // the server forgot every phone's address for alerts, this one's included
            return true
        } catch { self.error = error.localizedDescription; return false }
    }

    func deleteAccount() async -> Bool {
        do {
            let _: API.Empty = try await API.call("DELETE", "/me")
            if let id = user?.id ?? Store.shared.owner { Store.shared.discardParked(for: id); Parked.discard(id) }
            #if !APPCLIP
            if let id = user?.id ?? Store.shared.owner { BuiltTrips.discard(id); Kept.forget(id) }
            #endif
            Photos.deleteAll()
            Videos.deleteAll()
            PhotoSync.shared.reset()
            signOut(keepUnsynced: false, cancel: false)
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
}

/// Sign-ins ended on this phone that the server hasn't cancelled yet (signed out with no signal, say). Kept in the
/// Keychain and tried again when Chili opens or the connection comes back, so signing out always counts in the end.
@MainActor
enum SignOutQueue {
    private static let key = "signout.pending"
    private static var busy = false

    static func add(_ token: String) {
        Keychain.set((waiting + [token]).suffix(5).joined(separator: "\n"), for: key)
        Task { await flush() }
    }

    private static var waiting: [String] { (Keychain.get(key) ?? "").split(separator: "\n").map(String.init) }

    static func flush() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        for token in waiting {
            var req = URLRequest(url: AppConfig.apiBase.appendingPathComponent("api/native/auth/sign-out"), timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            // This phone's alerts stop with it, unless someone is signed in here again by now: then the address is theirs.
            let address = API.token == nil ? Push.address : nil
            req.httpBody = try? JSONEncoder().encode(address.map { ["pushToken": $0] } ?? [:])
            guard let (_, resp) = try? await URLSession.shared.data(for: req), let http = resp as? HTTPURLResponse,
                  http.url?.host == AppConfig.apiBase.host, http.statusCode == 200 || http.statusCode == 401 else { continue }
            // Done, or already over.
            let left = waiting.filter { $0 != token }
            Keychain.set(left.isEmpty ? nil : left.joined(separator: "\n"), for: key)
        }
    }
}

/// What only this phone knows about someone who signs out: their old city plans, what they chose for a guide, their taste
/// and every "Not for me". Put aside by account, so signing in again finds it. (Spots, lists and trips have their own.)
@MainActor
enum Parked {
    private static func url(_ file: URL, _ id: String) -> URL {
        let safe = String(id.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init)).prefix(64)
        return .applicationSupportDirectory.appending(path: "parked-\(safe)-\(file.lastPathComponent)")
    }
    static func put(_ file: URL, for id: String?) {
        guard let id, !AppConfig.demo, let d = try? Data(contentsOf: file) else { return }
        try? d.write(to: url(file, id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func take(_ file: URL, for id: String) -> Data? {
        guard !AppConfig.demo else { return nil }
        let u = url(file, id)
        guard let d = try? Data(contentsOf: u) else { return nil }
        try? FileManager.default.removeItem(at: u)
        return d
    }

    /// Small things kept in the settings and not in a file: verdicts still waiting for a name, unsent messages, imported places.
    private static let bits = ["unnamed", "chat.outbox", "chat.drafts", "rate", "rate.stamps"]
    private static func bit(_ name: String, _ id: String) -> String { "parked.\(name).\(id)" }
    static func putBit<T: Encodable>(_ v: T, _ name: String, for id: String?) {
        guard let id, !AppConfig.demo, let d = try? JSONEncoder().encode(v) else { return }
        UserDefaults.standard.set(d, forKey: bit(name, id))
    }
    static func takeBit<T: Decodable>(_ type: T.Type, _ name: String, for id: String) -> T? {
        guard !AppConfig.demo, let d = UserDefaults.standard.data(forKey: bit(name, id)) else { return nil }
        UserDefaults.standard.removeObject(forKey: bit(name, id))
        return try? JSONDecoder().decode(type, from: d)
    }

    static let tasteKeys = ["taste.budget", "taste.style", "taste.newcomer", "taste.looks", "taste.rejectedNames", "taste.notForMe", "taste.rejected", "money.home"]
    private static func key(_ id: String) -> String { "parked.taste.\(id)" }
    static func taste(for id: String) {
        guard !AppConfig.demo else { return }
        let d = UserDefaults.standard
        let kept = Dictionary(uniqueKeysWithValues: tasteKeys.compactMap { k in d.object(forKey: k).map { (k, $0) } })
        if !kept.isEmpty { d.set(kept, forKey: key(id)) }
    }
    static func tasteBack(for id: String) {
        let d = UserDefaults.standard
        guard !AppConfig.demo, let kept = d.dictionary(forKey: key(id)) else { return }
        for (k, v) in kept where d.object(forKey: k) == nil { d.set(v, forKey: k) }
        d.removeObject(forKey: key(id))
    }

    /// The account is gone: nothing of it is kept.
    static func discard(_ id: String) {
        UserDefaults.standard.removeObject(forKey: key(id))
        for b in bits { UserDefaults.standard.removeObject(forKey: bit(b, id)) }
        for f in ["trip-plans.json", "guides.json"] { try? FileManager.default.removeItem(at: url(URL(filePath: f), id)) }
    }
}

/// Everything this phone keeps for the person signed in, cleared together so the next account starts clean.
@MainActor
enum LocalData {
    static func wipeAccount(parkFor id: String?) {
        if let id { Store.shared.park(for: id) }
        Store.shared.wipeLocal()
        RateQueue.shared.wipe(parkFor: id)
        #if !APPCLIP
        PastFinds.shared.wipe()
        #endif
        WalletCard.shared.reset()
        ArchetypeStore.shared.reset()
        FriendProfiles.shared.reset()
        Follows.shared.reset()
        FriendYes.shared.reset()
        UserDefaults.standard.removeObject(forKey: AccountChoice.askedKey)
        SpotlightIndex.clear()
        URLCache.shared.removeAllCachedResponses()   // what the server last answered: visits, friends, photos
        PlaceImages.shared.forgetOwn()
        CalendarWatch.shared.forgetAccount()
        UserDefaults.standard.removeObject(forKey: "phone.last4")
        Social.shared.reset()
        ActivityStore.shared.reset()
        TotalSurprise.reset()
        MenuStore.shared.reset()
        FriendDishes.reset()
        BeenThere.shared.reset()
        WaitingAnswers.shared.reset()
        UnnamedLogs.shared.reset(parkFor: id)
        FormDrafts.reset(keepFor: id)
        Headed.reset()
        TripPlans.shared.reset(parkFor: id)
        #if !APPCLIP
        BuiltTrips.shared.reset(parkFor: id)
        Tables.shared.reset(parkFor: id); BookCount.shared.reset()
        OutNow.reset()
        GuideStore.shared.reset(parkFor: id)
        #endif
        Pro.shared.forgetAccount()
        #if !APPCLIP
        TabStore.shared.reset()
        WidgetBridge.shared.wipe()
        ShareCard.wipe()
        ReelInbox.shared.reset()
        Critics.shared.reset()
        FirstPicks.shared.reset()
        #endif
        GuideProgress.shared.reset()
        Leaderboards.shared.reset()
        Crews.shared.reset()
        Chats.shared.reset(parkFor: id)
        OutingStore.shared.reset()
        PastVisits.shared.reset()
        TasteTwins.shared.reset()
        HotRightNow.shared.reset()
        #if !APPCLIP
        TripDesk.shared.order = nil   // a trip still being made stops
        #endif
        ReviewAsk.reset()
        // Things learned about this person, not this phone: taste and every "Not for me", their Showdown code
        // and name, searches, setup progress. The next account starts fresh; looks and theme stay with the phone.
        if let id { Parked.taste(for: id) }
        for key in ["taste.budget", "taste.style", "taste.newcomer", "taste.looks", "taste.rejectedNames", "taste.notForMe",
                    "taste.rejected", "showdown-my-code", "showdown-name", "recentSearches", "setup.skipped", "setup.closed",
                    "friends.phoneCardHidden", "league.month", "leaderboard.period", "leaderboard.metric", "interests", "trackHabit", "surprise.recent", "surprise.mix", "friends.findableCardHidden", "money.home",
                    // How many joined through you (the server says again), who was already your friend, and when you log.
                    "ladder.best", "friend-watch", "log-last", "log-minutes",
                    // The weekly share note, and when a card was last shared.
                    "share.last", "share.note.at", "share.note.place", "share.note.told", "share.note.ignored"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        // Nudges and recaps about the last person's spots. Whatever applies to the next one is set up again.
        AlertLine.removeAll()
        NudgeBook.reset()
    }
}

extension Session: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
        }
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - Private photos: stored on this phone only, encrypted at rest by iOS file protection

enum Photos {
    private static var root: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Photos", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                     attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        return dir
    }

    /// Saves a downscaled JPEG and returns its file name.
    static func save(_ image: UIImage) -> String? {
        let maxSide: CGFloat = 2048
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1   // pixels, not points: at 3x this wrote 6000px files
        let resized = UIGraphicsImageRenderer(size: size, format: fmt).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = resized.jpegData(compressionQuality: 0.82) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do {
            try data.write(to: root.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return name
        } catch { return nil }
    }

    static func load(_ name: String) -> UIImage? { UIImage(contentsOfFile: root.appendingPathComponent(name).path) }
    static func data(_ name: String) -> Data? { try? Data(contentsOf: root.appendingPathComponent(name)) }
    static func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path) }

    /// Stores already-encoded JPEG bytes (a photo coming back from the account) and returns its file name.
    static func write(_ data: Data) -> String? {
        guard UIImage(data: data) != nil else { return nil }
        let name = UUID().uuidString + ".jpg"
        do {
            try data.write(to: root.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return name
        } catch { return nil }
    }

    /// Removes the files here and from the account backup.
    @MainActor
    static func delete(_ names: [String]) {
        names.forEach { try? FileManager.default.removeItem(at: root.appendingPathComponent($0)) }
        PhotoSync.shared.forget(names)
    }
    static func deleteAll() { try? FileManager.default.removeItem(at: root) }
}

