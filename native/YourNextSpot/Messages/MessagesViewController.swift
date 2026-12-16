import UIKit
import SwiftUI
import Messages

/// Chili in iMessage: start a Showdown right in the group chat. Everyone taps the bubble to join in the app.
final class MessagesViewController: MSMessagesAppViewController {
    private var host: UIHostingController<MessagesRoot>?
    private let model = MessagesModel()

    override func viewDidLoad() {
        super.viewDidLoad()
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
    static let red = UIColor(red: 0.898, green: 0.263, blue: 0.176, alpha: 1)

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
            layout.subcaption = String(localized: "Chili Showdown · tap to join")
            layout.trailingCaption = r.room.code
            let msg = MSMessage(session: MSSession())
            msg.layout = layout
            msg.url = Self.api.appendingPathComponent("showdown/\(r.room.code)")
            msg.summaryText = "Chili Showdown \(r.room.code)"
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

    /// The picture in the chat bubble: chilli red, a big VS and the code.
    static func bubble(code: String, host: String) -> UIImage {
        let size = CGSize(width: 600, height: 400)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            red.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            let cream = UIColor(red: 1, green: 0.96, blue: 0.92, alpha: 1)
            cream.withAlphaComponent(0.16).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 380, y: -80, width: 320, height: 320))
            ctx.cgContext.fillEllipse(in: CGRect(x: -90, y: 220, width: 260, height: 260))
            let title = NSAttributedString(string: "VS", attributes: [.font: UIFont.systemFont(ofSize: 150, weight: .heavy), .foregroundColor: cream])
            title.draw(at: CGPoint(x: 44, y: 60))
            let sub = NSAttributedString(string: host.isEmpty ? "Showdown" : String(localized: "\(host)'s Showdown"),
                                         attributes: [.font: UIFont.systemFont(ofSize: 40, weight: .semibold), .foregroundColor: cream])
            sub.draw(at: CGPoint(x: 48, y: 250))
            let c = NSAttributedString(string: String(localized: "Code \(code)"), attributes: [.font: UIFont.monospacedSystemFont(ofSize: 34, weight: .semibold), .foregroundColor: cream.withAlphaComponent(0.85)])
            c.draw(at: CGPoint(x: 48, y: 306))
        }
    }
}

struct MessagesRoot: View {
    @ObservedObject var model: MessagesModel
    private let red = Color(uiColor: MessagesModel.red)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let code = model.selectedCode {
                Text("Showdown \(code)").font(.system(size: 22, weight: .bold))
                Text("Swipe on spots, vote in the face-offs, and the group gets a winner in two minutes.")
                    .font(.system(size: 15)).foregroundStyle(.secondary)
                Button { model.join(code) } label: {
                    Text("Join in Chili").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(.white).background(red, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            } else {
                Text("Where are we going?").font(.system(size: 22, weight: .bold))
                TextField("Your name", text: $model.name)
                    .font(.system(size: 17)).padding(12)
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Button { Task { await model.start() } } label: {
                    Text(model.busy ? "Setting the table…" : "Start a Showdown").font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(.white).background(red, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .disabled(model.busy)
                if let e = model.error { Text(e).font(.system(size: 14)).foregroundStyle(red) }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}
