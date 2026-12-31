import SwiftUI

// MARK: - The parts of a chat that aren't about a place: answers, reactions, links, typing, search

/// What you can put on a message without writing one. Raw values are the server's (REACTIONS in server/src/routes/chats.ts).
enum ChatFeeling: String, CaseIterable, Identifiable {
    case heart, yes, ha, spicy
    var id: String { rawValue }

    /// Said by VoiceOver, and never shown.
    var word: String {
        switch self {
        case .heart: String(localized: "Love it")
        case .yes: String(localized: "Yes to that")
        case .ha: String(localized: "Ha")
        case .spicy: String(localized: "Spicy")
        }
    }
    /// nil: the word "Ha" itself is the mark.
    private var symbol: String? {
        switch self {
        case .heart: "heart.fill"
        case .yes: "hand.thumbsup.fill"
        case .ha: nil
        case .spicy: "flame.fill"
        }
    }
    @ViewBuilder var mark: some View {
        if let symbol { Image(systemName: symbol).scaledFont(13, .bold, cap: 1.35) } else { Text("Ha").scaledFont(13, .heavy, cap: 1.35) }
    }
    /// For a menu, which only takes pictures: the word drawn as one.
    @MainActor var icon: Image {
        if let symbol { return Image(systemName: symbol) }
        return Image(uiImage: Self.haha).renderingMode(.template)
    }
    @MainActor private static let haha: UIImage = {
        let words = NSAttributedString(string: "Ha", attributes: [.font: UIFont.systemFont(ofSize: 19, weight: .heavy)])
        return UIGraphicsImageRenderer(size: words.size()).image { _ in words.draw(at: .zero) }.withRenderingMode(.alwaysTemplate)
    }()
}

/// The marks on a message's corner. Tapping takes yours off.
struct ReactionMarks: View {
    let all: [ChatReaction]
    var name: (String?) -> String
    var takeOff: (ChatFeeling) -> Void

    private var known: [(mine: Bool, by: String?, what: ChatFeeling)] { all.compactMap { r in ChatFeeling(rawValue: r.kind).map { (r.mine, r.by, $0) } } }

    var body: some View {
        let mine = known.first { $0.mine }?.what
        Button { if let mine { takeOff(mine) } } label: {
            HStack(spacing: 8) {
                // The same one from several of you shows once, with how many.
                ForEach(ChatFeeling.allCases.filter { f in known.contains { $0.what == f } }) { f in
                    let n = known.filter { $0.what == f }.count
                    HStack(spacing: 4) {
                        f.mark.foregroundStyle(Ember.ember)
                        if n > 1 { Text("\(n)").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink) }
                    }
                }
            }
            .padding(.horizontal, 12).frame(minHeight: 28)
            .background(Ember.solidGlass, in: Capsule())
            .overlay(Capsule().strokeBorder(Ember.line))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).disabled(mine == nil)
        .accessibilityLabel(known.map { ($0.mine ? String(localized: "You") : name($0.by)) + ": " + $0.what.word }.joined(separator: ", "))
        .accessibilityHint(mine == nil ? "" : String(localized: "Takes yours off"))
    }
}

/// The message being answered or edited, above the box, with a way out.
struct ChatStrip: View {
    let title: String
    let words: String
    var close: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Capsule().fill(Ember.ember).frame(width: 4).frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.ink)
                Text(words).font(.system(.footnote)).foregroundStyle(Ember.ink2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(action: close) {
                Image(systemName: "xmark").scaledFont(13, .bold, cap: 1.35).foregroundStyle(Ember.ink2).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Cancel")
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The place a plan is about, above the box: nothing goes to your friend until you send it.
struct ReadyPlace: View {
    let place: Place
    let first: String
    var send: () -> Void
    var close: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            PlaceThumb(place: place, size: CGSize(width: 150, height: 150), corner: 12).frame(width: 52, height: 52).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(place.name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(2)
                Text("Send it to \(first), then pick a day together.").font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Send", action: send).buttonStyle(.cream).accessibilityIdentifier("chat.ready.send")
            Button(action: close) {
                Image(systemName: "xmark").scaledFont(13, .bold, cap: 1.35).foregroundStyle(Ember.ink2).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Cancel")
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain).accessibilityIdentifier("chat.ready")
    }
}

/// Your friend is writing.
struct TypingBubble: View {
    let first: String
    var body: some View {
        Image(systemName: "ellipsis").scaledFont(20, .bold, cap: 1.35).foregroundStyle(Ember.ink2)
            .symbolEffect(.variableColor.iterative, options: .repeating)   // design-ok: it is waiting, for a friend who is writing
            .padding(.horizontal, 16).frame(minHeight: 44)
            .background(Ember.wash, in: Corner.shape(Corner.tile))
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(first) is typing")
    }
}

// MARK: Links

/// A page someone put in a message: its name when there is one, and whose page it is.
struct ChatLinkRow: View {
    let url: URL
    let mine: Bool
    var open: () -> Void
    @State private var title: String?

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: LinkTitles.isVideo(url) ? "play.fill" : "link").scaledFont(15, .bold, cap: 1.35)
                    .foregroundStyle(Ember.ink).frame(width: 40, height: 40).background(Ember.wash, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(title ?? LinkTitles.plain(url)).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(2)
                    Text(LinkTitles.site(url)).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(1)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: 280, alignment: .leading)
            .plate(Corner.shape(Corner.tile))
            .contentShape(Corner.shape(Corner.tile))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the page")
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .task(id: url) { title = await LinkTitles.shared.title(url) }
    }
}

/// What a page calls itself, asked for once. Never from Instagram, Facebook or Threads: Meta doesn't allow it.
@MainActor
final class LinkTitles {
    static let shared = LinkTitles()
    private var known: [URL: String?] = [:]

    nonisolated static func site(_ u: URL) -> String {
        let h = u.host()?.lowercased() ?? ""
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }
    nonisolated private static func on(_ u: URL, _ sites: [String]) -> Bool { let h = site(u); return sites.contains { h == $0 || h.hasSuffix("." + $0) } }
    nonisolated static func isVideo(_ u: URL) -> Bool {
        on(u, ["tiktok.com", "youtube.com", "youtu.be"]) || on(u, ["instagram.com"]) && ["/reel", "/reels", "/share/r"].contains { u.path.hasPrefix($0) }
    }
    /// What it's called before we know better, or when we're not allowed to ask.
    nonisolated static func plain(_ u: URL) -> String {
        if on(u, ["instagram.com"]) { return isVideo(u) ? String(localized: "A Reel") : String(localized: "An Instagram page") }
        if on(u, ["tiktok.com"]) { return String(localized: "A TikTok") }
        return String(localized: "A page")
    }
    /// Only a named site on the open web: never a number, a machine on the same Wi-Fi, or Meta.
    nonisolated static func mayAsk(_ u: URL) -> Bool {
        let h = site(u), last = h.split(separator: ".").last ?? ""
        return u.scheme == "https" && u.port == nil && u.user() == nil && h.contains(".") && last.count > 1 && last.allSatisfy(\.isLetter)
            && !["local", "internal", "localhost", "lan", "home"].contains(String(last))
            && !on(u, ["instagram.com", "facebook.com", "fb.com", "fb.watch", "threads.net", "threads.com", "meta.com"])
    }

    func title(_ u: URL) async -> String? {
        if let t = known[u] { return t }
        guard !AppConfig.demo, Self.mayAsk(u) else { return nil }
        var r = URLRequest(url: u, timeoutInterval: 8)
        r.setValue("text/html", forHTTPHeaderField: "Accept")
        guard let (bytes, res) = try? await Self.plainSession.bytes(for: r, delegate: OnlyOpenWeb()) else { return nil }   // no signal: asks again next time
        guard (res as? HTTPURLResponse)?.statusCode == 200, res.mimeType?.contains("html") == true else { known[u] = .some(nil); return nil }
        var data = Data()
        do { for try await b in bytes { data.append(b); if data.count > 200_000 { break } } } catch { return nil }
        let t = Self.read(String(decoding: data, as: UTF8.self))
        known[u] = .some(t)
        return t
    }

    /// No cookies and nothing kept: the page learns only that someone opened it.
    private static let plainSession: URLSession = { let c = URLSessionConfiguration.ephemeral; c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; return URLSession(configuration: c) }()

    nonisolated static func read(_ html: String) -> String? {
        var t: String?
        if let m = html.firstMatch(of: /(?i)<meta[^>]+property=["']og:title["'][^>]+content="([^"]+)"/) { t = String(m.1) }
        else if let m = html.firstMatch(of: /(?i)<meta[^>]+content="([^"]+)"[^>]+property=["']og:title["']/) { t = String(m.1) }
        else if let m = html.firstMatch(of: /(?i)<title[^>]*>([^<]+)<\/title>/) { t = String(m.1) }
        for (a, b) in [("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&rsquo;", "\u{2019}"), ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")] {
            t = t?.replacingOccurrences(of: a, with: b)
        }
        t = t?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t?.isEmpty == false ? String(t!.prefix(140)) : nil
    }

    /// A page that sends you on to somewhere we wouldn't ask isn't followed.
    private final class OnlyOpenWeb: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest) async -> URLRequest? {
            q.url.map(LinkTitles.mayAsk) == true ? q : nil
        }
    }
}

/// A message's words with its links to tap.
enum ChatWords {
    private static let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// Web pages only: nothing a friend writes can ring, mail or open anything else.
    static func links(_ t: String) -> [(range: Range<String.Index>, url: URL)] {
        guard t.contains("."), let finder else { return [] }
        return finder.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { m in
            guard let u = m.url, let r = Range(m.range, in: t), var c = URLComponents(url: u, resolvingAgainstBaseURL: false), ["http", "https"].contains(c.scheme?.lowercased() ?? "") else { return nil }
            c.scheme = "https"
            return c.url.map { (r, $0) }
        }
    }
    static func styled(_ t: String) -> AttributedString {
        var out = AttributedString(t)
        for l in links(t) {
            guard let a = AttributedString.Index(l.range.lowerBound, within: out), let b = AttributedString.Index(l.range.upperBound, within: out) else { continue }
            out[a..<b].link = l.url
            out[a..<b].underlineStyle = .single
        }
        return out
    }
}

// MARK: Swipe to answer

private struct SwipeToAnswer: ViewModifier {
    let on: Bool
    var answer: () -> Void
    @State private var x: CGFloat = 0
    @State private var ready = false
    private static let far: CGFloat = 56

    func body(content: Content) -> some View {
        content
            .offset(x: x)
            .background(alignment: .leading) {
                Image(systemName: "arrowshape.turn.up.left.fill").scaledFont(15, .bold, cap: 1.35).foregroundStyle(ready ? Ember.link : Ember.ink2)
                    .opacity(min(1, x / Self.far)).accessibilityHidden(true)
            }
            .gesture(AnswerPan(on: on) { dx in
                x = dx < Self.far ? max(0, dx) : Self.far + (dx - Self.far) * 0.2
                if ready != (dx >= Self.far) { ready = dx >= Self.far }
            } onEnd: { done in
                if done, ready { answer() }
                ready = false
                withAnimation(Weight.settle) { x = 0 }
            })
            .sensoryFeedback(trigger: ready) { _, now in now ? .impact(weight: .medium) : nil }
    }
}

extension View {
    /// Swipe a message to the right to answer it.
    func swipeToAnswer(_ on: Bool = true, _ answer: @escaping () -> Void) -> some View { modifier(SwipeToAnswer(on: on, answer: answer)) }
}

/// Only a finger moving to the right, and never one that started at the screen's edge: that's the way back.
private struct AnswerPan: UIGestureRecognizerRepresentable {
    let on: Bool
    var onChange: (CGFloat) -> Void
    var onEnd: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.delegate = context.coordinator
        g.maximumNumberOfTouches = 1
        return g
    }
    func updateUIGestureRecognizer(_ g: UIPanGestureRecognizer, context: Context) { g.isEnabled = on }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        switch g.state {
        case .changed: onChange(g.translation(in: g.view).x)
        case .ended: onEnd(true)
        case .cancelled, .failed: onEnd(false)
        default: break
        }
    }
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return false }
            let v = p.velocity(in: p.view), from = p.location(in: nil).x - p.translation(in: nil).x
            return v.x > 0 && v.x > abs(v.y) * 1.4 && from > 32
        }
    }
}

// MARK: Finding something in it

struct ChatSearch: View {
    let friend: Friend
    /// The message to go to.
    var pick: (ChatMessage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @State private var found: [ChatMessage] = []
    /// What `found` is the answer to.
    @State private var answered: String?
    @State private var failed = false
    @State private var tries = 0
    @State private var looking = true

    private var q: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if failed {
                        LoadFailedRow(title: String(localized: "Couldn't search this chat.")) { tries += 1 }.padding(.top, 24)
                    } else if q.count > 1, answered == q, found.isEmpty {
                        Text("Nothing with those words").font(.system(.body)).foregroundStyle(Ember.ink2).padding(.top, 24)
                    }
                    ForEach(q.count > 1 ? found : []) { m in
                        Button { dismiss(); pick(m) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text(m.mine ? String(localized: "You") : FirstName.of((m.by.flatMap { Chats.shared.face($0, in: friend) } ?? friend).name)).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                                    Spacer(minLength: 8)
                                    Text(m.createdAt.formatted(date: .abbreviated, time: .omitted)).font(.system(.footnote)).foregroundStyle(Ember.ink2)
                                }
                                Text(m.text ?? "").font(.system(.body)).foregroundStyle(Ember.ink).lineLimit(3).multilineTextAlignment(.leading)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12).contentShape(Rectangle())
                        }
                        .buttonStyle(.row).lineBelow()
                        .accessibilityIdentifier("chat.found")
                    }
                }
                .padding(.horizontal, Theme.margin).readableColumn()
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.ground)
            .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .searchable(text: $words, isPresented: $looking, placement: .navigationBarDrawer(displayMode: .always), prompt: friend.crewId == nil ? Text("Search your chat with \(FirstName.of(friend.name))") : Text("Search this chat"))
            .task(id: "\(q)-\(tries)") {
                failed = false
                guard q.count > 1 else { found = []; answered = nil; return }
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
                let r = await Chats.shared.search(q, with: friend.id)
                if Task.isCancelled { return }
                if let r { found = r; answered = q } else { failed = true }
            }
        }
        .presentationDetents([.large]).presentationBackground(Theme.ground)
    }
}
