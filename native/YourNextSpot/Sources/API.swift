import Foundation
import Security
import Network
import AuthenticationServices
import CryptoKit
import UIKit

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
                Connectivity.shared.online = path.status == .satisfied
                if !was && path.status == .satisfied { await Store.shared.flush() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "connectivity"))
    }
}

// MARK: - API client

enum APIError: LocalizedError {
    case offline, unauthorized, server(String), decoding
    var errorDescription: String? {
        switch self {
        case .offline: "You're offline. We'll sync when you're back."
        case .unauthorized: "You've been signed out. Sign in again to keep syncing."
        case .server(let m): m
        case .decoding: "Something went wrong on our side. Try again in a moment."
        }
    }
}

struct API {
    static var token: String? { Keychain.get("token") }

    static func call<T: Decodable>(_ method: String, _ path: String, body: (any Encodable)? = nil,
                                   query: [String: String] = [:], as: T.Type = T.self) async throws -> T {
        var comps = URLComponents(url: AppConfig.apiBase.appendingPathComponent("api/native" + path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var req = URLRequest(url: comps.url!, timeoutInterval: 20)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder.api.encode(AnyEncodable(body))
        }
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) }
        catch let e as URLError where [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost].contains(e.code) {
            throw APIError.offline
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw APIError.unauthorized }
        guard (200..<300).contains(status) else {
            let msg = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw APIError.server(msg ?? "Something went wrong (\(status)). Try again.")
        }
        if T.self == Empty.self { return Empty() as! T }
        do { return try JSONDecoder.api.decode(T.self, from: data) } catch { throw APIError.decoding }
    }

    struct Empty: Decodable {}

    /// Raw bytes from an authorised GET, e.g. a profile photo.
    static func data(_ path: String) async throws -> Data {
        var req = URLRequest(url: AppConfig.apiBase.appendingPathComponent("api/native" + path), timeoutInterval: 20)
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw APIError.server("Not found") }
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
}

struct AuthResponse: Decodable { let token: String; let user: MeUser }

@MainActor
final class Session: NSObject, ObservableObject {
    static let shared = Session()
    @Published var user: MeUser?
    @Published var busy = false
    @Published var error: String?

    var signedIn: Bool { user != nil || AppConfig.demo }

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: "me"), let u = try? JSONDecoder().decode(MeUser.self, from: data), API.token != nil {
            user = u
        }
    }

    private func adopt(_ r: AuthResponse) async {
        Keychain.set(r.token, for: "token")
        save(r.user)
        await Store.shared.pullEverything()
    }

    func save(_ u: MeUser?) {
        user = u
        UserDefaults.standard.set(u.flatMap { try? JSONEncoder().encode($0) }, forKey: "me")
    }

    func refresh() async {
        guard API.token != nil else { return }
        do {
            struct R: Decodable { let user: MeUser }
            let r: R = try await API.call("GET", "/me")
            save(r.user)
        } catch APIError.unauthorized { signOut() } catch {}
    }

    // Apple
    func handleApple(_ result: Result<ASAuthorization, Error>) async {
        guard case .success(let auth) = result,
              let cred = auth.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = cred.identityToken, let token = String(data: tokenData, encoding: .utf8) else {
            if case .failure(let e) = result, (e as? ASAuthorizationError)?.code == .canceled { return }
            error = "Apple sign-in didn't finish. Try again."
            return
        }
        let name = [cred.fullName?.givenName, cred.fullName?.familyName].compactMap { $0 }.joined(separator: " ")
        // Apple's one-time code lets the server unlink Sign in with Apple if you ever delete your account.
        let code = cred.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        struct Body: Encodable { let identityToken: String; let fullName: String?; let authorizationCode: String? }
        await run { try await API.call("POST", "/auth/apple", body: Body(identityToken: token, fullName: name.isEmpty ? nil : name, authorizationCode: code)) }
    }

    // Google, via the system web sheet with PKCE (no SDK needed)
    func signInWithGoogle() async {
        let clientID = AppConfig.googleClientID
        guard !clientID.isEmpty else { return }
        let scheme = "com.googleusercontent.apps." + clientID.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        let redirect = "\(scheme):/oauth2redirect"
        let verifier = Data((0..<32).map { _ in UInt8.random(in: 0...255) }).base64URL
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [.init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect),
                        .init(name: "response_type", value: "code"), .init(name: "scope", value: "openid email profile"),
                        .init(name: "code_challenge", value: challenge), .init(name: "code_challenge_method", value: "S256")]
        do {
            let callback: URL = try await withCheckedThrowingContinuation { cont in
                let s = ASWebAuthenticationSession(url: c.url!, callbackURLScheme: scheme) { url, err in
                    if let url { cont.resume(returning: url) } else { cont.resume(throwing: err ?? APIError.server("Cancelled")) }
                }
                s.presentationContextProvider = self
                s.start()
            }
            guard let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value else { return }
            var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = ["code": code, "client_id": clientID, "redirect_uri": redirect, "grant_type": "authorization_code", "code_verifier": verifier]
                .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")" }.joined(separator: "&").data(using: .utf8)
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let idToken = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["id_token"] as? String else {
                error = "Google sign-in didn't finish. Try again."; return
            }
            struct Body: Encodable { let idToken: String }
            await run { try await API.call("POST", "/auth/google", body: Body(idToken: idToken)) }
        } catch {
            if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { return }
            self.error = "Google sign-in didn't finish. Try again."
        }
    }

    private func run(_ call: () async throws -> AuthResponse) async {
        busy = true; error = nil
        defer { busy = false }
        do { await adopt(try await call()) } catch { self.error = error.localizedDescription }
    }

    func update(displayName: String? = nil, shareVisits: Bool? = nil) async {
        struct Body: Encodable { let displayName: String?; let shareVisits: Bool? }
        struct R: Decodable { let user: MeUser }
        if let r: R = try? await API.call("PATCH", "/me", body: Body(displayName: displayName, shareVisits: shareVisits)) { save(r.user) }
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
        } catch { self.error = error.localizedDescription }
    }

    func signOut() {
        Keychain.set(nil, for: "token")
        save(nil)
        Store.shared.wipeLocal()
    }

    func deleteAccount() async -> Bool {
        do {
            let _: API.Empty = try await API.call("DELETE", "/me")
            Photos.deleteAll()
            PhotoSync.shared.reset()
            signOut()
            return true
        } catch { self.error = error.localizedDescription; return false }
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

