import UIKit
import SwiftUI
import Messages

/// Chili in iMessage: start a Showdown right in the group chat. Everyone taps the bubble to join in the app.
final class MessagesViewController: MSMessagesAppViewController {
    private var host: UIHostingController<MessagesRoot>?
    private let model = MessagesModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        BrandFace.register()
        model.insert = { [weak self] message in
            guard let convo = self?.activeConversation else { return }
            convo.insert(message) { _ in }
            self?.requestPresentationStyle(.compact)
        }
        model.openURL = { [weak self] url in self?.extensionContext?.open(url, completionHandler: nil) }
        let h = UIHostingController(rootView: MessagesRoot(model: model))
        addChild(h)
        h.view.translatesAutoresizingMaskIntoConstraints = false
        h.view.backgroundColor = .clear
        view.addSubview(h.view)
        NSLayoutConstraint.activate([
            h.view.leadingAnchor.constraint(equalTo: view.leadingAnchor), h.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            h.view.topAnchor.constraint(equalTo: view.topAnchor), h.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        h.didMove(toParent: self)
        host = h
    }

    override func willBecomeActive(with conversation: MSConversation) {
        model.selectedCode = Self.code(from: conversation.selectedMessage?.url)
    }

    override func didSelect(_ message: MSMessage, conversation: MSConversation) {
        model.selectedCode = Self.code(from: message.url)
    }

    static func code(from url: URL?) -> String? {
        guard let url, let i = url.pathComponents.firstIndex(of: "showdown"), i + 1 < url.pathComponents.count else { return nil }
        return url.pathComponents[i + 1]
    }
}

@MainActor
final class MessagesModel: ObservableObject {
    @Published var selectedCode: String?
    @Published var busy = false
    @Published var error: String?
    @AppStorage("name") var name = ""
    var insert: (MSMessage) -> Void = { _ in }
    var openURL: (URL) -> Void = { _ in }

    static let api = URL(string: "https://server-production-86e3bd3e.up.railway.app")!
    /// Chili's one red (Ember.yes in the app): A3172B, a touch lighter at night.
    static let chili = UIColor(red: 163 / 255, green: 23 / 255, blue: 43 / 255, alpha: 1)
    static let button = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 179 / 255, green: 32 / 255, blue: 47 / 255, alpha: 1) : chili }
    /// The red for words, readable on either background (Ember.ember).
    static let words = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 224 / 255, green: 74 / 255, blue: 85 / 255, alpha: 1) : chili }

    /// Makes a room, drops the invite bubble into the chat, and opens Chili as the host.
    func start() async {
        busy = true; defer { busy = false }
        error = nil
        struct Body: Encodable { let name: String; let vibe: String }
        struct R: Decodable { struct Room: Decodable { let code: String }; struct Me: Decodable { let id: String; let secret: String }; let room: Room; let me: Me }
        do {
            var req = URLRequest(url: Self.api.appendingPathComponent("api/native/showdown"))
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(Body(name: name.isEmpty ? "Host" : name, vibe: "Anything good"))
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let r = try JSONDecoder().decode(R.self, from: data)

            let layout = MSMessageTemplateLayout()
            layout.image = Self.bubble(code: r.room.code, host: name)
            layout.caption = String(localized: "Where are we going?")
            layout.subcaption = String(localized: "Pick with friends · tap to join")
            layout.trailingCaption = r.room.code
            let msg = MSMessage(session: MSSession())
            msg.layout = layout
            msg.url = Self.api.appendingPathComponent("showdown/\(r.room.code)")
            msg.summaryText = "Pick with friends \(r.room.code)"
            insert(msg)

            var c = URLComponents()
            c.scheme = "yournextspot"; c.host = "showdown"; c.path = "/\(r.room.code)"
            c.queryItems = [URLQueryItem(name: "id", value: r.me.id), URLQueryItem(name: "s", value: r.me.secret)]
            if let url = c.url { openURL(url) }
        } catch {
            self.error = String(localized: "Couldn't start a game. Check your connection and try again.")
        }
    }

    func join(_ code: String) {
        if let url = URL(string: "yournextspot://showdown/\(code)") { openURL(url) }
    }

    /// The picture in the chat bubble: flat chili, a big VS and the code.
    static func bubble(code: String, host: String) -> UIImage {
        let size = CGSize(width: 600, height: 400)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            chili.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            let cream = UIColor(red: 1, green: 243 / 255, blue: 232 / 255, alpha: 1)
            // The app's own heading face, drawn large. A long name shrinks to fit: it's never cut off at the edge.
            func draw(_ s: String, _ points: CGFloat, at: CGPoint) {
                func face(_ p: CGFloat) -> UIFont { UIFont(name: BrandFace.name(for: 76), size: p) ?? .systemFont(ofSize: p, weight: .bold) }
                let room = size.width - at.x * 2, wide = (s as NSString).size(withAttributes: [.font: face(points)]).width
                let font = face(points * min(1, room / max(1, wide)))
                NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: cream]).draw(at: CGPoint(x: at.x, y: at.y + (face(points).lineHeight - font.lineHeight) / 2))
            }
            draw("VS", 168, at: CGPoint(x: 44, y: 36))
            draw(host.isEmpty ? String(localized: "Pick with friends") : String(localized: "Pick with \(host)"), 46, at: CGPoint(x: 48, y: 240))
            let c = NSAttributedString(string: String(localized: "Code \(code)"), attributes: [.font: UIFont.monospacedSystemFont(ofSize: 34, weight: .semibold), .foregroundColor: cream.withAlphaComponent(0.85)])
            c.draw(at: CGPoint(x: 48, y: 306))
        }
    }
}

struct MessagesRoot: View {
    @ObservedObject var model: MessagesModel
    private let red = Color(uiColor: MessagesModel.button)
    private let title = Font.custom(BrandFace.name(for: 24), size: 24, relativeTo: .title2)

    var body: some View {
        // Large text needs more room than iMessage gives an app under the keyboard: then it scrolls.
        ScrollView { content }.scrollBounceBehavior(.basedOnSize)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let code = model.selectedCode {
                Text("Game \(code)").font(title)
                Text("Swipe on spots, vote in the face-offs, and the group gets a winner in two minutes.")
                    .font(.system(.subheadline)).foregroundStyle(.secondary)
                Button { model.join(code) } label: {
                    Text("Join in Chili").font(.system(.body, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(.white).background(red, in: Capsule())
                }
            } else {
                Text("Where are we going?").font(title)
                TextField("Your name", text: $model.name)
                    .font(.system(.body)).padding(12)
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Button { Task { await model.start() } } label: {
                    Text(model.busy ? "Loading…" : "Pick with friends").font(.system(.body, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(.white).background(red, in: Capsule())
                }
                .disabled(model.busy)
                if let e = model.error { Text(e).font(.system(.footnote)).foregroundStyle(Color(uiColor: MessagesModel.words)) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }
}
