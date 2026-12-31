#if !APPCLIP
import SwiftUI
import MultipeerConnectivity
import NearbyInteraction

// MARK: - Clink: hold two phones together at the table and you're friends.
//
// Both people open Clink. The phones find each other over Multipeer (the same local-network permission Showdown's
// "Happening near you" uses), connect encrypted, and swap their signed invite links, which never go out in the open.
// Phones with the U1/U2 chip then measure the gap with Nearby Interaction: once they're a hand apart, it clinks.
// Older phones show a "Clink with Anousha" button instead. On a clink each phone says yes to the other's link, so
// you're friends at once, and an ember wave crosses the screen from the edge the other phone touched. Then your
// taste match counts up, or "New friends" when you haven't been to the same places yet.
// Someone without Chili sees a QR for your invite link on your screen.

@MainActor
final class ClinkLink: NSObject, ObservableObject {
    enum Stage: Equatable { case looking, found(String), touching, done }
    @Published private(set) var stage: Stage = .looking
    /// How close the other phone is, 0 (far) to 1 (touching), when the chip can tell. Drives the glow.
    @Published private(set) var closeness: Double = 0
    @Published private(set) var canMeasure = false
    /// What the other phone sent: their first name and their invite link.
    private(set) var theirs: Hello?

    struct Hello: Codable { let name: String; let code: String; let key: String?; let token: Data? }

    private static let service = "chili-clink"
    private let peer = MCPeerID(displayName: String(UUID().uuidString.prefix(8)))
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var ni: NISession?
    private var started = false

    var mine: Hello? {
        guard let s = Session.shared.user?.inviteUrl, let u = URLComponents(string: s) else { return nil }
        let code = u.path.split(separator: "/").last.map(String.init) ?? ""
        guard !code.isEmpty else { return nil }
        let key = u.queryItems?.first { $0.name == "k" }?.value
        let name = (Session.shared.user?.displayName ?? "").split(separator: " ").first.map(String.init) ?? ""
        return Hello(name: name, code: code, key: key, token: niToken)
    }

    private var niToken: Data? {
        guard let t = ni?.discoveryToken else { return nil }
        return try? NSKeyedArchiver.archivedData(withRootObject: t, requiringSecureCoding: true)
    }

    func start() {
        guard !started else { return }
        started = true
        if AppConfig.demo { Task { await demo() }; return }
        if NISession.deviceCapabilities.supportsPreciseDistanceMeasurement {
            let s = NISession()
            s.delegate = self
            ni = s
            canMeasure = true
        }
        let ses = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .required)
        ses.delegate = self
        session = ses
        let a = MCNearbyServiceAdvertiser(peer: peer, discoveryInfo: nil, serviceType: Self.service)
        a.delegate = self
        a.startAdvertisingPeer()
        advertiser = a
        let b = MCNearbyServiceBrowser(peer: peer, serviceType: Self.service)
        b.delegate = self
        b.startBrowsingForPeers()
        browser = b
    }

    func stop() {
        advertiser?.stopAdvertisingPeer(); advertiser = nil
        browser?.stopBrowsingForPeers(); browser = nil
        session?.disconnect(); session = nil
        ni?.invalidate(); ni = nil
        started = false
    }

    /// The button on phones that can't measure, or a tap on the name: clink now.
    func clinkNow() {
        guard case .found = stage else { return }
        touched()
    }

    private func touched() {
        guard stage != .touching, stage != .done else { return }
        stage = .touching
        // Tell the other phone, so it clinks at the same moment even if its own reading lags.
        if let s = session, !s.connectedPeers.isEmpty { try? s.send(Data("clink".utf8), toPeers: s.connectedPeers, with: .reliable) }
    }

    func finished() { stage = .done; stop() }

    fileprivate func received(_ data: Data) {
        if String(data: data, encoding: .utf8) == "clink" { touched(); return }
        guard let h = try? JSONDecoder().decode(Hello.self, from: data) else { return }
        theirs = h
        if case .looking = stage { stage = .found(h.name) }
        if let t = h.token, let ni,
           let token = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NIDiscoveryToken.self, from: t) {
            ni.run(NINearbyPeerConfiguration(peerToken: token))
        }
    }

    fileprivate func connected(_ id: MCPeerID) {
        guard let s = session, let me = mine, let d = try? JSONEncoder().encode(me) else { return }
        try? s.send(d, toPeers: [id], with: .reliable)
    }

    fileprivate func distance(_ m: Float) {
        // 30 cm away is 0, touching is 1.
        closeness = max(0, min(1, Double(0.30 - m) / 0.24))
        if m < 0.09, case .found = stage { touched() }
    }

    private func demo() async {
        canMeasure = true
        try? await Task.sleep(for: .seconds(1.6))
        theirs = Hello(name: "Anousha", code: "DEMO", key: nil, token: nil)
        stage = .found("Anousha")
        for i in 1...10 { try? await Task.sleep(for: .milliseconds(120)); closeness = Double(i) / 10 }
        touched()
    }
}

extension ClinkLink: MCSessionDelegate, MCNearbyServiceBrowserDelegate, MCNearbyServiceAdvertiserDelegate, NISessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        guard state == .connected else { return }
        Task { @MainActor in self.connected(peerID) }
    }
    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in self.received(data) }
    }
    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: (any Error)?) {}

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        Task { @MainActor in
            // Only one side invites, or the two invitations cross and neither connects.
            guard let s = self.session, self.peer.displayName < peerID.displayName, s.connectedPeers.isEmpty else { return }
            browser.invitePeer(peerID, to: s, withContext: nil, timeout: 10)
        }
    }
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {}
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                                withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        Task { @MainActor in
            // One table, one friend: the first phone to ask is the one.
            guard let s = self.session, s.connectedPeers.isEmpty else { invitationHandler(false, nil); return }
            invitationHandler(true, s)
        }
    }

    nonisolated func session(_ session: NISession, didUpdate nearbyObjects: [NINearbyObject]) {
        guard let d = nearbyObjects.first?.distance else { return }
        Task { @MainActor in self.distance(d) }
    }
    nonisolated func session(_ session: NISession, didInvalidateWith error: any Error) {
        Task { @MainActor in self.canMeasure = false }
    }
}

// MARK: - The screen

struct ClinkView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @StateObject private var link = ClinkLink()
    @State private var pulse = false
    @State private var wave: CGFloat = 0
    @State private var friend: Friend?
    @State private var match: Int?
    @State private var shown = 0
    @State private var both: Int?
    @State private var failed = false

    private var theirName: String? {
        if case .found(let n) = link.stage { return n }
        return link.theirs?.name
    }

    var body: some View {
        ZStack {
            Ember.night.ignoresSafeArea()
            // On all but the largest phones the rings are smaller and higher, clear of the words under them.
            GeometryReader { g in
                let small = g.size.height < 850
                rings.scaleEffect(small ? 0.75 : 1)
                    .position(x: g.size.width / 2, y: small ? max(170, g.size.height - 476) : g.size.height / 2 - 60)
            }
            // Flat chili, rising from the top edge where the other phone touched.
            GeometryReader { g in
                Ember.yes
                    .frame(height: g.size.height * 1.3 * wave)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea()
            }
            .allowsHitTesting(false)
            content
        }
        .alwaysDarkScreen()
        .overlay(alignment: .topLeading) {
            IconCircle(icon: "xmark", label: String(localized: "Close"), size: 44) { link.stop(); dismiss() }.padding(.horizontal, Theme.margin).padding(.top, 8)
        }
        .onAppear { link.start(); pulse = !still }
        .onDisappear { link.stop() }
        .onChange(of: link.stage) { _, s in if s == .touching { Task { await clink() } } }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.5), trigger: theirName)
    }

    // Rings that breathe while looking, and pull together as the other phone comes close.
    private var rings: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .strokeBorder(Ember.yes, lineWidth: 1.5)
                    .frame(width: 180 + CGFloat(i) * 90, height: 180 + CGFloat(i) * 90)
                    .scaleEffect(pulse ? 1.08 - link.closeness * 0.3 : 0.94 - link.closeness * 0.3)
                    .opacity((0.55 - Double(i) * 0.15) * (friend == nil ? 1 : 0))
                    .animation(.easeInOut(duration: 1.6).repeatForever().delay(Double(i) * 0.25), value: pulse)   // design-ok: waiting for the other phone
            }
            Circle().fill(Ember.yes).frame(width: 120, height: 120)
                .scaleEffect(1 + link.closeness * 0.15)
                .overlay { Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit().padding(32).foregroundStyle(Ember.cream) }
                .opacity(friend == nil ? 1 : 0)
                .animation(.spring(response: 0.3), value: link.closeness)
        }
    }

    @ViewBuilder private var content: some View {
        VStack(spacing: 16) {
            Spacer()
            if let friend {
                result(friend)
            } else {
                Text(theirName.map { String(localized: "\($0) is here") } ?? String(localized: "Hold your phones together"))
                    .typo(.title).multilineTextAlignment(.center)
                    .foregroundStyle(Ember.cream)
                    .contentTransition(.opacity)
                    .padding(.horizontal, 32)
                Text(subline).font(.system(.body)).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 32)
                if let n = theirName, !link.canMeasure {
                    EmberButton(title: String(localized: "Clink with \(n)"), icon: "hand.wave.fill") { link.clinkNow() }
                        .padding(.horizontal, 48).padding(.top, 8)
                }
                if failed {
                    Text("That didn't go through. Try once more.").font(.footnote).foregroundStyle(Ember.saffronText)
                }
                noChili
            }
        }
        .padding(.bottom, 24)
        .foregroundStyle(.white)
        .animation(.spring(response: 0.45, dampingFraction: 0.82), value: theirName)
    }

    private var subline: String {
        if theirName != nil { return link.canMeasure ? String(localized: "Hold the tops of your phones together.") : String(localized: "Tap to add each other as friends.") }
        return String(localized: "They open Clink on their Chili too. Top edges together, and you're friends.")
    }

    /// Not on Chili yet: your link as a QR, for their camera.
    @ViewBuilder private var noChili: some View {
        if theirName == nil, let s = session.user?.inviteUrl {
            HStack(spacing: 16) {
                QRCode(text: s).frame(width: 64, height: 64).padding(8).background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Not on Chili yet?").font(.system(.subheadline, weight: .semibold))
                    Text("Their camera opens your invite.").font(Typo.secondary).foregroundStyle(.white.opacity(0.65))
                }
                Spacer()
            }
            .accessibilityElement(children: .combine)
            .padding(16)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 24).padding(.top, 16)
        }
    }

    private func result(_ f: Friend) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: -16) {
                MyFace(size: 84).overlay(Circle().strokeBorder(Ember.cream, lineWidth: 2))
                Avatar(friend: f, size: 84).overlay(Circle().strokeBorder(Ember.cream, lineWidth: 2))
            }
            if let match {
                Text("\(shown)%").typo(.poster).monospacedDigit()
                    .foregroundStyle(Ember.cream)
                    .contentTransition(.numericText(value: Double(shown)))
                Text(TasteMatch.verdict(match).name).typo(.title)
                Text(TasteMatch.verdict(match).line).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.75)).padding(.horizontal, 32)
            } else {
                Text("You and \(TasteMatch.first(f.name))").typo(.large).multilineTextAlignment(.center)
                Text(both.map { $0 > 0 ? String(localized: "Friends now. You've both been to \($0) of the same spots.") : String(localized: "You're friends now. You can log a spot together.") }
                     ?? String(localized: "You're friends now. You can log a spot together."))
                    .multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.75)).padding(.horizontal, 32)
            }
            EmberButton(title: String(localized: "Done")) { dismiss() }
                .padding(.horizontal, 48).padding(.top, 12)
        }
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    private func clink() async {
        Haptics.unlocked()
        withAnimation(.easeOut(duration: still ? 0.2 : 0.9)) { wave = 1 }
        let f = await befriend()
        guard let f else {
            failed = true
            withAnimation(.easeIn(duration: 0.4)) { wave = 0 }
            return
        }
        link.finished()
        try? await Task.sleep(for: .milliseconds(450))
        withAnimation(.easeInOut(duration: 0.8)) { wave = 0.36 }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { friend = f }
        await loadTaste(f)
    }

    private func befriend() async -> Friend? {
        if AppConfig.demo { return Friend(id: "demo-anousha", name: "Anousha Rao") }
        guard let h = link.theirs else { return nil }
        struct Body: Encodable { let code: String; let key: String? }
        struct R: Decodable { let friend: Friend; let status: String? }
        guard let r: R = try? await API.call("POST", "/friends/invite", body: Body(code: h.code, key: h.key)) else { return nil }
        await store.pullFriends()
        return r.friend
    }

    private func loadTaste(_ f: Friend) async {
        let t: FriendProfile.Taste?
        if AppConfig.demo { t = .init(shared: 7, agreement: 82, bothLoved: [], splits: []); both = 7 }
        else {
            let p: FriendProfile? = try? await API.call("GET", "/friends/\(f.id)/profile", query: ["tz": TimeZone.current.identifier])
            t = p?.taste
            both = p?.bothBeenCount
        }
        guard let a = t?.agreement, (t?.shared ?? 0) >= TasteMatch.threshold else { return }
        match = a
        TasteMatch.markCounted(f.id)
        if still { shown = a; return }
        // Count up fast, then ease into the number.
        let steps = 24
        for i in 1...steps {
            try? await Task.sleep(for: .milliseconds(18 + i * 3))
            withAnimation(.snappy(duration: 0.12)) { shown = Int(Double(a) * Double(i) / Double(steps)) }
        }
        Haptics.ranked()
    }
}
#endif
