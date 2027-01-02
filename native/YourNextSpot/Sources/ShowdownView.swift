import SwiftUI
import MapKit
import GroupActivities
import StoreKit

/// Chili Showdown, full screen. Each phase of the room has its own screen.
struct ShowdownView: View {
    @EnvironmentObject var sd: Showdown

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            Group {
                switch sd.room?.phase {
                case nil:
                    if sd.opening { SDLoading(text: String(localized: "Getting the places ready…")) } else { SDStartScreen() }
                case .lobby?: SDLobbyScreen()
                case .swipe?:
                    if sd.me?.swiped == true || (sd.room.map { sd.swipedIDs.count >= $0.deck.count } ?? false) { SDWaitingScreen() }
                    else { SDSwipeScreen() }
                case .finals?: SDFinalsScreen()
                case .done?: SDWinnerScreen()
                }
            }
            // A plain, quick fade between steps: a slide plus fade made the winner screen lag mid-way.
            .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.3), value: sd.room?.phase)
        .overlay(alignment: .topLeading) {
            if sd.room?.phase != .done {
                IconCircle(icon: "xmark", label: String(localized: "Leave the game"), size: 44) { sd.close() }
                .padding(.leading, Theme.margin).padding(.top, 8)
            }
        }
        .alert("Hmm", isPresented: Binding(get: { sd.error != nil }, set: { if !$0 { sd.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(sd.error ?? "") }
    }
}

/// The title between the close button and the edge; what scrolls under is gone before it reaches it.
struct SDBar: View {
    var body: some View {
        Text("Pick with friends").font(Typo.headline).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity).frame(height: 52)
            .background {
                VStack(spacing: 0) {
                    Theme.ground
                    LinearGradient(colors: [Theme.ground, Theme.ground.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 16)
                }
                .padding(.bottom, -16).ignoresSafeArea(edges: .top).allowsHitTesting(false)
            }
    }
}

// MARK: - Start: host or join

struct SDStartScreen: View {
    @EnvironmentObject var sd: Showdown
    @EnvironmentObject var session: Session
    @ObservedObject private var nearby = Nearby.shared
    @State private var name = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Can't decide where to go?").typo(.large).fixedSize(horizontal: false, vertical: true)
                    Text("Everyone votes on places, and Chili picks the winner. It takes about two minutes.")
                        .font(Typo.body).foregroundStyle(Ember.ink2)
                }
                .staggerIn(0)

                SDFaceOffArt().frame(height: 210).staggerIn(1)

                VStack(spacing: 0) {
                    SDStep(n: 1, title: String(localized: "Drop in your spots"), text: String(localized: "Your hit list goes in, plus places nearby that fit the mood."))
                    SDStep(n: 2, title: String(localized: "Swipe for 15 seconds"), text: String(localized: "Everyone at once. Right if you'd go, left if not."))
                    SDStep(n: 3, title: String(localized: "Vote in the face-offs"), text: String(localized: "Vote between the top four. If there's a tie, we flip a coin."))
                }
                .padding(.vertical, 8)
                .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                .staggerIn(2)

                if session.user?.displayName == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("What should we call you?").typo(.group)
                        TextField("Your first name", text: $name)
                            .font(Typo.body).textContentType(.givenName)
                            .padding(16).quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                            .onChange(of: name) { _, n in sd.savedName = n.trimmingCharacters(in: .whitespaces) }
                    }
                    .staggerIn(3)
                }

                SDNearbyGames()

                SDCodeEntry().staggerIn(4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin)
            .padding(.top, 8)
            .padding(.bottom, Theme.clearTabBar)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) { SDBar() }
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: sd.busy ? String(localized: "Getting the places ready…") : String(localized: "Start a game"), icon: "flame.fill") { Task { await sd.create() } }
                .disabled(sd.busy)
                .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 8)
                .bottomGround()
        }
        .onAppear { name = sd.savedName; nearby.browse() }
        .animation(.easeInOut(duration: 0.25), value: nearby.games)
    }
}

/// "Got a code?": six boxes. A full code joins that game straight away, wherever its host is.
struct SDCodeEntry: View {
    @EnvironmentObject var sd: Showdown
    @State private var code = ""
    @FocusState private var codeFocus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Got a code?").typo(.group)
                Text("Type a friend's code to join their game, from anywhere.").font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            ZStack {
                HStack(spacing: 8) {
                    ForEach(0..<Showdown.codeLength, id: \.self) { i in
                        let chars = Array(code)
                        Text(i < chars.count ? String(chars[i]) : "")
                            .typo(.title).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity).frame(height: 58)
                            .emberSurface(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Corner.small, style: .continuous)
                                .strokeBorder(codeFocus && i == min(chars.count, Showdown.codeLength - 1) ? Ember.ember : .clear, lineWidth: 2))
                    }
                }
                TextField("", text: $code)
                    .focused($codeFocus)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled().keyboardType(.asciiCapable)
                    .foregroundStyle(.clear).tint(.clear)
                    .accessibilityLabel("Friend's code")
                    .onChange(of: code) { _, c in
                        let clean = String(c.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(Showdown.codeLength))
                        if clean != c { code = clean }
                        if clean.count == Showdown.codeLength {
                            codeFocus = false
                            Task { await sd.join(clean); code = "" }
                        }
                    }
            }
            .contentShape(Rectangle())
            .onTapGesture { codeFocus = true }
        }
    }
}

/// Games on phones in the same room (no typing needed). A shortcut only: codes work at any distance.
struct SDNearbyGames: View {
    @EnvironmentObject var sd: Showdown
    @ObservedObject private var nearby = Nearby.shared

    var body: some View {
        let games = nearby.games.filter { $0.code != sd.room?.code }
        if !games.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Happening near you").typo(.group)
                ForEach(games) { g in
                    Button { Task { await sd.join(g.code) } } label: {
                        HStack(spacing: 12) {
                            SDFace(name: g.host, size: 42)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: g.host == String(localized: "Me") || g.host.isEmpty ? String(localized: "A game near you") : String(localized: "\(g.host)'s game")).font(Typo.headline).foregroundStyle(Theme.ink)
                                Text("Code \(g.code)").font(Typo.secondary).foregroundStyle(Ember.ink2)
                            }
                            Spacer()
                            Text("Join").font(Typo.headline).foregroundStyle(Theme.onPrimary)
                                .padding(.horizontal, 16).padding(.vertical, 12).emberFill(Capsule())
                        }
                        .padding(16).emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                    }
                    .buttonStyle(.pressable)
                }
            }
            .transition(.opacity)
        }
    }
}

struct SDStep: View {
    let n: Int, title: String, text: String
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Text("\(n)").typo(.group).foregroundStyle(Theme.primaryText)
                .frame(width: 34, height: 34).glass(Circle(), shadow: false)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Typo.headline)
                Text(text).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

/// Two spots facing off, gently bobbing, with a VS seal between them. Straight edges only, nothing tilted.
struct SDFaceOffArt: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @EnvironmentObject var store: Store
    @State private var bob = false
    var body: some View {
        let picks = Array((store.wantToGo + store.visits.map(\.place)).prefix(2))
        HStack(spacing: -16) {
            card(picks.first, fallback: .restaurant).offset(y: bob ? 0 : 8)
            Image(systemName: "bolt.fill").scaledFont(26, .black, cap: 1.35).foregroundStyle(.white)
                .frame(width: 60, height: 60).emberFill(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous), glow: false)
                .overlay(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous).strokeBorder(Theme.ground, lineWidth: 5))
                .accessibilityLabel("versus")
                .zIndex(2)
                .scaleEffect(bob ? 1 : 0.96)
            card(picks.dropFirst().first, fallback: .bar).offset(y: bob ? 0 : -8)
        }
        .frame(maxWidth: .infinity)
        .onAppear { withAnimation(still ? nil : Weight.settle) { bob = true } }
    }

    @ViewBuilder private func card(_ p: Place?, fallback: Experience) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let p {
                SpotHero(place: p, size: CGSize(width: 300, height: 360)).frame(height: 180).clipped()
            } else {
                KindFlat(kind: fallback).frame(height: 180)
            }
        }
        .frame(width: 150)
        .background(Ember.ink.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .shadow(color: Ember.shadow.opacity(0.12), radius: 14, y: 8)
    }
}

/// A person in the game: their initial on a steady colour.
struct SDFace: View {
    let name: String
    var size: CGFloat = 52
    var ring: Color? = nil
    var body: some View {
        let p = SDPlayer(id: name, name: name, swiped: false, offered: 0)
        // A friend looks the way they do everywhere else: their photo, or their own colour.
        Group {
            if let f = Store.shared.friend(named: name) { Avatar(friend: f, size: size) } else { Monogram(initial: p.initial, hue: p.hue, size: size) }
        }
            .overlay { if let ring { Circle().strokeBorder(ring, lineWidth: 3).padding(-4) } }
    }
}

// MARK: - Lobby: the code, who's in, the vibe, your picks

struct SDLobbyScreen: View {
    @EnvironmentObject var sd: Showdown
    @State private var inviting = false
    @State private var pickingCity = false
    @State private var askingStart = false
    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var nearby = Nearby.shared
    @StateObject private var faceTime = GroupStateObserver()

    var body: some View {
        if let room = sd.room {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header(room)
                    cityCard(room)
                    codeCard(room)
                    if room.players.count == 1 {
                        SDCodeEntry()
                        SDNearbyGames()
                    }
                    players(room)
                    vibes(room)
                    picks
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, Theme.clearTabBar)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) { SDBar() }
            .safeAreaInset(edge: .bottom) { bottom(room) }
            .onAppear { nearby.browse() }
            .task { await sd.updateHere() }
            .onChange(of: scene) { _, p in if p == .active { Task { await sd.updateHere() } } }
            .sheet(isPresented: $pickingCity) { CityPicker(current: room.city?.name) { c in await sd.setCity(c) }.presentationDetents([.medium, .large]).presentationBackground(Theme.ground) }
            .sheet(isPresented: $inviting) { SDInviteSheet().presentationDetents([.medium, .large]).presentationBackground(Theme.ground) }
            .animation(.easeInOut(duration: 0.25), value: room.players.count == 1)
            .animation(.easeInOut(duration: 0.25), value: nearby.games)
        } else {
            SDLoading(text: String(localized: "Getting the places ready…"))
        }
    }

    private func header(_ room: SDRoom) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(room.players.count == 1 ? "Can't decide where to go?" : "Where are we going?")
                .typo(.large).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            if room.players.count == 1 {
                Text("Give friends your code, or type theirs. Everyone swipes, the top four face off, and Chili names a winner. About two minutes.")
                    .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: The city

    /// Someone in the game is somewhere else, and nobody has said "play anyway" yet.
    private func unsettled(_ room: SDRoom) -> Bool {
        room.allHere == false && room.city.map { !sd.awayAccepted.contains(awayKey(room, $0)) } ?? false
    }
    private func awayKey(_ room: SDRoom, _ c: SDCity) -> String {
        ([c.name] + room.players.filter { $0.away == true }.map(\.id).sorted()).joined(separator: "|")
    }
    private func playAnyway(_ room: SDRoom) {
        guard let c = room.city else { return }
        _ = withAnimation(.easeOut(duration: 0.2)) { sd.awayAccepted.insert(awayKey(room, c)) }
    }
    /// "Mei is in Dubai", "You're in Dubai", "Mei and Arjun are somewhere else".
    private func awayLine(_ room: SDRoom) -> String {
        let away = room.players.filter { $0.away == true }
        guard away.count == 1, let p = away.first else {
            let names = away.prefix(2).map { $0.id == sd.meID ? String(localized: "you") : $0.name }.joined(separator: ", ")
            return away.count > 2 ? String(localized: "\(names) and \(away.count - 2) more are somewhere else.") : String(localized: "Elsewhere right now: \(names).")
        }
        if let city = p.city {
            return p.id == sd.meID ? String(localized: "You're in \(city).") : String(localized: "\(p.name) is in \(city).")
        }
        return p.id == sd.meID ? String(localized: "You're somewhere else.") : String(localized: "\(p.name) is somewhere else.")
    }

    @ViewBuilder private func cityCard(_ room: SDRoom) -> some View {
        if let city = room.city {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "mappin.and.ellipse").scaledFont(16, .semibold, cap: 1.35).foregroundStyle(.white)
                        .frame(width: 40, height: 40).emberFill(Circle(), glow: false)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Picking a place in").font(Typo.secondary).foregroundStyle(Ember.ink2)
                        Text(locCity(city.name)).typo(.section).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 8)
                    if sd.isHost {
                        Button("Change city") { pickingCity = true }.buttonStyle(.textLink).fixedSize()
                    }
                }
                if unsettled(room) {
                    Hairline()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Not everyone's in \(locCity(city.name))").font(Typo.headline).foregroundStyle(Ember.ink)
                        Text("\(awayLine(room)) Every spot will be in \(locCity(city.name)). Play for \(locCity(city.name)) anyway?")
                            .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    EmberButton(title: String(localized: "Continue"), height: 44) { playAnyway(room) }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .emberSurface(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        } else if sd.isHost {
            // No location: the host can still say where.
            GlassButton(title: String(localized: "Pick the city"), icon: "mappin.and.ellipse") { pickingCity = true }
        }
    }

    private func codeCard(_ room: SDRoom) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                if sd.onMyCode {
                    Text("My code").font(Typo.headline).foregroundStyle(Ember.link)
                    Text("Friends type this under Got a code and land in your game, wherever they are. It never changes.")
                        .font(Typo.caption).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                } else {
                    Text(verbatim: sd.gameName).font(Typo.headline).foregroundStyle(Ember.link)
                    Text(sd.isHost ? "Friends type this under Got a code to join, wherever they are." : "Pass this code on to bring more people in.")
                        .font(Typo.caption).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                }
            }
            HStack(spacing: 8) {
                ForEach(Array(room.code.enumerated()), id: \.offset) { i, ch in
                    // Flexible: six fixed 62 pt boxes came to 412 pt, wider than a phone, and pushed the whole lobby off-screen.
                    Text(String(ch)).typo(.large).foregroundStyle(Ember.ember)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity).frame(height: 64)
                        .glass(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous), shadow: false)
                        .staggerIn(i, step: 0.07)
                }
            }
            if let url = sd.shareURL {
                HStack(alignment: .center, spacing: 16) {
                    QRCode(text: url.absoluteString)
                        .frame(width: 92, height: 92)
                        .padding(8).background(.white, in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Friends in the room see this game on their Chili. Anyone else can scan, type the code or tap your link.")
                            .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                // Invite friends gets the full width, so it never breaks onto two lines beside the others.
                if Session.shared.user != nil, !Store.shared.friends.isEmpty {
                    Button { inviting = true } label: { Label("Invite friends", systemImage: "person.2.fill").lineLimit(1).minimumScaleFactor(0.8) }
                        .buttonStyle(EmberButtonStyle(height: 52, wide: true))
                }
                let sideBySide = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                sideBySide {
                    ShareLink(item: url, message: Text("Where are we going? Pick with me on Chili, code \(room.code)")) {
                        Label("Send link", systemImage: "paperplane.fill").lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .buttonStyle(GlassButtonStyle(height: 52, wide: true))
                    if faceTime.isEligibleForGroupSession {
                        Button { Task { await sd.shareOnFaceTime() } } label: {
                            Label("SharePlay", systemImage: "shareplay").lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .buttonStyle(GlassButtonStyle(height: 52, wide: true))
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .emberSurface(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
    }

    private func players(_ room: SDRoom) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(room.players.count == 1 ? "Just you so far" : "\(room.players.count) in the game").typo(.section)
                Spacer()
                Text(deckLine(room)).font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(room.players) { p in
                        VStack(spacing: 8) {
                            SDFace(name: p.name, size: 56, ring: p.id == room.hostId ? Ember.ember : nil)
                            Text(p.id == sd.meID ? String(localized: "You") : p.name).font(Typo.caption.weight(.medium)).lineLimit(1).fixedSize()
                            Text(p.away == true ? (p.city.map(locCity) ?? String(localized: "Away")) : p.offered == 0 ? String(localized: "Picking…") : String(localized: "\(p.offered) in")).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1).fixedSize()
                        }
                        .frame(minWidth: 68)
                        .transition(.opacity)
                    }
                    VStack(spacing: 8) {
                        Circle().fill(Ember.wash)
                            .frame(width: 56, height: 56)
                            .overlay(Image(systemName: "plus").scaledFont(18, .semibold, cap: 1.35).foregroundStyle(Ember.ink2))
                        Text("Waiting").font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(1).fixedSize()
                    }
                    .frame(minWidth: 68)
                }
                .padding(.vertical, 8).padding(.horizontal, 4)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: room.players.count)
        // Covers for the first cards, as soon as the deck is known, so the first swipes show photos.
        .task(id: room.deck.count) { await PlaceImages.shared.prefetch(room.deck.prefix(4).map(\.place), size: SDSwipeCard.picture) }
    }

    private func deckLine(_ room: SDRoom) -> String {
        let n = min(12, room.players.map(\.offered).reduce(0, +) + room.nearbyCount)
        return n == 0 ? String(localized: "Deck's empty") : String(localized: "\(n) spots in the deck")
    }

    @ViewBuilder private func vibes(_ room: SDRoom) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("What's the mood?").typo(.section)
                if sd.findingNearby { ProgressView().padding(.leading, 4) }
            }
            if sd.isHost {
                FlowLayout(spacing: 8) {
                    ForEach(SDVibe.all) { v in
                        Button { sd.setVibe(v) } label: { TagChip(text: loc(v.id), color: v.experience.color, selected: sd.vibe == v) }
                            .buttonStyle(.pressable)
                    }
                }
                Text(room.city.map { "We'll add up to ten places in \($0.name) that fit, on top of everyone's hit lists." } ?? "We'll add up to ten places near you that fit, on top of everyone's hit lists.")
                    .font(Typo.secondary).foregroundStyle(Ember.ink2)
            } else {
                HStack(spacing: 8) {
                    TagChip(text: loc(room.vibe), selected: true)
                    Text(sd.host.map { "\($0.name) picks the mood" } ?? "The host picks the mood").font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
            }
        }
    }

    @ViewBuilder private var picks: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Add places from your list").typo(.section)
                    Spacer()
                    if !sd.pickable.isEmpty { Text("\(sd.myPicks.count) of 8 in").font(Typo.secondary).foregroundStyle(Ember.ink2) }
                }
                if !sd.pickable.isEmpty {
                    Text("Tick places from your list to add them. Everyone still votes.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            if sd.pickable.isEmpty {
                Text("Your hit list is empty. Save places you want to try and you can add them next time.")
                    .font(Typo.secondary).foregroundStyle(Ember.ink2)
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(sd.pickable) { p in
                        let on = sd.myPicks.contains(p.id)
                        Button { sd.togglePick(p) } label: {
                            HStack(spacing: 12) {
                                PlaceThumb(place: p, size: CGSize(width: 48, height: 48), corner: 12).frame(width: 48, height: 48)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(p.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                                    Text(Store.shared.visited(p) ? String(localized: "Been, \(p.subtitle)") : p.subtitle).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer()
                                Image(systemName: on ? "checkmark" : "plus")
                                    .scaledFont(14, .bold, cap: 1.8).foregroundStyle(Ember.ink)
                                    .frame(width: 32, height: 32)
                                    .background { if on { Circle().fill(Ember.yes) } else { Circle().fill(Ember.ink.opacity(0.08)) } }
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(on ? "Take \(p.name) out of the deck" : "Add \(p.name) to the deck")
                        .sensoryFeedback(.selection, trigger: on)
                    }
                }
                .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
            }
        }
    }

    @ViewBuilder private func bottom(_ room: SDRoom) -> some View {
        VStack(spacing: 8) {
            if sd.isHost {
                PrimaryButton(title: room.players.count == 1 ? String(localized: "Start anyway") : String(localized: "Start the game"), icon: "flame.fill") { if unsettled(room) { askingStart = true } else { Task { await sd.start() } } }
                    .disabled(sd.busy)
                    .confirmationDialog(room.city.map { "Not everyone's in \($0.name). Play for \($0.name) anyway?" } ?? "Not everyone's in the same city. Play for it anyway?", isPresented: $askingStart, titleVisibility: .visible) {
                        Button("Play anyway") { playAnyway(room); Task { await sd.start() } }
                        Button("Change city") { pickingCity = true }
                    }
                if room.players.count == 1 {
                    Text("You can play on your own or with friends.").font(Typo.caption).foregroundStyle(Ember.ink2)
                }
            } else {
                HStack(spacing: 12) {
                    SDDots()
                    Text(sd.host.map { "Waiting for \($0.name) to start" } ?? "Waiting for the host to start").font(Typo.headline).foregroundStyle(Ember.ink)
                }
                .frame(maxWidth: .infinity, minHeight: 52)
                .glass(Capsule(), shadow: false)
            }
        }
        .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 8)
        .bottomGround()
    }
}

/// Three dots that fade in and out while we wait on someone. Nothing moves, so Reduce Motion keeps them.
struct SDDots: View {
    @State private var on = false
    var color: Color = Theme.primary
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(color).frame(width: 7, height: 7)
                    .opacity(on ? 1 : 0.25)
                    .animation(.easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.2), value: on)   // design-ok: waiting on a player
            }
        }
        .onAppear { on = true }
    }
}

// MARK: - Swipe round: 15 seconds, everyone at once

struct SDSwipeScreen: View {
    @EnvironmentObject var sd: Showdown
    @State private var drag: CGSize = .zero
    /// The swipe round's real length, taken when it starts, so the ring empties in step with the clock.
    @State private var swipeTotal: Double = 0
    @State private var lastYes: Bool? = nil

    var body: some View {
        if let room = sd.room {
            let left = room.deck.filter { !sd.swipedIDs.contains($0.id) }
            VStack(spacing: 16) {
                header(room)
                ZStack {
                    ForEach(Array(left.prefix(3).enumerated().reversed()), id: \.element.id) { i, c in
                        SDSwipeCard(card: c, hint: i == 0 ? hint : 0, top: i == 0)
                            .scaleEffect(i == 0 ? 1 : 1 - CGFloat(i) * 0.05)
                            .offset(y: CGFloat(i) * 16)
                            .offset(i == 0 ? drag : .zero)
                            .opacity(i == 2 ? 0.6 : 1)
                            .zIndex(Double(10 - i))
                            .gesture(dragGesture(c), including: i == 0 ? .all : .subviews)
                            .transition(.asymmetric(insertion: .identity,
                                                    removal: .offset(x: (lastYes ?? true) ? 500 : -500).combined(with: .opacity)))
                    }
                }
                .frame(maxHeight: .infinity)
                .padding(.horizontal, 20)
                HStack(spacing: 20) {
                    swipeButton(icon: "xmark", label: String(localized: "Nah"), color: Color.secondary) { if let c = left.first { decide(c, false) } }
                    swipeButton(icon: "heart.fill", label: String(localized: "I'd go"), color: Theme.primary) { if let c = left.first { decide(c, true) } }
                }
                .padding(.bottom, 12)
            }
            .padding(.top, 4)   // the question, the X and the clock on one line
            .sensoryFeedback(.impact(weight: .medium), trigger: sd.swipedIDs.count)
            // The next few cards' photos, fetched while this one is up.
            .task(id: left.first?.id) { await PlaceImages.shared.prefetch(left.prefix(4).map(\.place), size: SDSwipeCard.picture) }
        }
    }

    private var hint: CGFloat { max(-1, min(1, drag.width / 120)) }

    private func header(_ room: SDRoom) -> some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            let leftMs = max(0, (room.swipeEndsAt ?? sd.now) - sd.now)
            let total = max(swipeTotal, leftMs, 1000)
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Would you go?").typo(.section)
                    Text("\(min(sd.swipedIDs.count + 1, room.deck.count)) of \(room.deck.count), \(loc(room.vibe))").font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                Spacer()
                ZStack {
                    Circle().stroke(Ember.ink.opacity(0.1), lineWidth: 6)
                    Circle().trim(from: 0, to: leftMs / total)
                        .stroke(leftMs < 8000 ? AnyShapeStyle(Ember.ember) : AnyShapeStyle(Ember.ink), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.2), value: leftMs)
                    Text("\(Int(ceil(leftMs / 1000)))").typo(.group).contentTransition(.numericText(countsDown: true))
                }
                .frame(width: 54, height: 54)
            }
            // Beside the X, which floats over the top left corner.
            .padding(.leading, Theme.margin + 44 + 12).padding(.trailing, Theme.margin)
            .onChange(of: leftMs <= 0) { _, out in if out { Task { await sd.sendSwipes() } } }
        }
        .task(id: room.swipeEndsAt) { swipeTotal = max(1000, (room.swipeEndsAt ?? sd.now) - sd.now) }
    }

    private func dragGesture(_ c: SDCard) -> some Gesture {
        DragGesture()
            .onChanged { v in drag = CGSize(width: v.translation.width, height: v.translation.height * 0.25) }
            .onEnded { v in
                if abs(v.translation.width) > 110 || abs(v.predictedEndTranslation.width) > 260 { decide(c, v.translation.width > 0) }
                else { withAnimation(.spring(duration: 0.35, bounce: 0.4)) { drag = .zero } }
            }
    }

    private func decide(_ c: SDCard, _ yes: Bool) {
        lastYes = yes
        withAnimation(.spring(duration: 0.4, bounce: 0.15)) {
            sd.swipe(c, yes: yes)
            drag = .zero
        }
    }

    private func swipeButton(icon: String, label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                // "I'd go" is the hot one: an ember circle that glows. "Nah" is glass.
                Group {
                    if color == Theme.primary {
                        Image(systemName: icon).scaledFont(26, .bold, cap: 1.35).foregroundStyle(.white)
                            .frame(width: 74, height: 74).emberFill(Circle())
                    } else {
                        Image(systemName: icon).scaledFont(26, .bold, cap: 1.35).foregroundStyle(Ember.ink)
                            .frame(width: 74, height: 74).glass(Circle(), shadow: false)
                    }
                }
                Text(label).font(Typo.secondary.weight(.medium)).foregroundStyle(Ember.ink2)
            }
        }
        .buttonStyle(.pressable)
    }
}

struct SDSwipeCard: View {
    static let picture = CGSize(width: 700, height: 972)
    let card: SDCard
    /// -1 (leaning nah) to 1 (leaning yes), while dragging.
    var hint: CGFloat = 0
    /// Cards waiting underneath show only their picture, so nothing peeks through or stacks up.
    var top = true
    @State private var wordsHeight: CGFloat = 0

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottomLeading) {
                Theme.inkOnLight   // solid, so the card underneath never shows through
                // With no photo the map goes down to the words: stopping halfway left a big black gap between the two.
                PlaceThumb(place: card.place, size: Self.picture, corner: 0, hero: true, words: 0.5, street: SDFaceOff.street(wordsHeight, 40, g.size.height))
                VStack(alignment: .leading, spacing: 8) {
                    if !card.from.isEmpty {
                        Label(fromLine, systemImage: "bookmark.fill").scaledFont(15, .semibold)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .glass(Capsule(), dark: true, shadow: false)
                    } else {
                        Label("Nearby", systemImage: "location.fill").scaledFont(15, .semibold)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .glass(Capsule(), dark: true, shadow: false)
                    }
                    FullName(card.name, step: .large)
                    if let had = card.had {
                        Label(had, systemImage: "fork.knife").font(Typo.secondary).lineLimit(2)
                    }
                    HStack(spacing: 8) {
                        Text(card.line).font(Typo.secondary.weight(.medium)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        if let r = card.verdict {
                            HStack(spacing: 4) {
                                RatingMark(rating: r, size: 16)
                                Text(r.word).font(.system(.subheadline, weight: .semibold)).lineLimit(1).fixedSize()
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4).background(.white.opacity(0.18), in: Capsule())
                        }
                    }
                }
                .foregroundStyle(.white)
                .sameInBothModes()   // white words on the picture need the dark glass, in light mode too
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsHeight = $0 }
                .padding(20)
                .opacity(top ? 1 : 0)
            }
            .overlay(alignment: .top) {
                // What it is, always: the kind of spot and its cuisine, so nobody swipes blind.
                HStack(spacing: 8) {
                    card.experience.glyph(color: card.experience.onColor).frame(width: 14, height: 14)
                    Text([card.experience.single, card.cuisine].compactMap { $0.map(loc) }.joined(separator: ", "))
                }
                .scaledFont(15, .semibold).foregroundStyle(card.experience.onColor)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(card.experience.color, in: Capsule())
                .padding(.top, 16)
                .opacity(top && hint == 0 ? 1 : 0)
            }
            .overlay(alignment: .topLeading) { stamp("YES", Theme.primary).opacity(Double(max(0, hint))) }
            .overlay(alignment: .topTrailing) { stamp("NAH", Rating.never.color).opacity(Double(max(0, -hint))) }
            .clipShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous).strokeBorder(Ember.ember, lineWidth: 3).opacity(Double(max(0, hint))))
            .shadow(color: Ember.shadow.opacity(0.18), radius: 18, y: 10)
        }
        .aspectRatio(0.72, contentMode: .fit)
    }

    private var fromLine: String {
        card.from.count == 1 ? String(localized: "On \(card.from[0])'s hit list") : String(localized: "On \(card.from.count) hit lists")
    }

    /// Which way you're leaning: an ember pill for yes, a glass one for nah. Level, never stamped on.
    @ViewBuilder private func stamp(_ word: String, _ color: Color) -> some View {
        let label = Text(word == "YES" ? "I'd go" : "Nah").scaledFont(17, .bold, cap: 1.8).foregroundStyle(.white)
            .padding(.horizontal, 16).frame(height: 42)
        Group {
            if word == "YES" { label.emberFill(Capsule()) } else { label.background(.black.opacity(0.62), in: Capsule()) }
        }
        .padding(20)
    }
}

/// Done swiping before the clock: watch the others finish.
struct SDWaitingScreen: View {
    @EnvironmentObject var sd: Showdown
    var body: some View {
        if let room = sd.room {
            VStack(spacing: 24) {
                Spacer()
                Text("Votes are in.").typo(.large)
                Text(room.players.count <= 1 ? "Tallying your picks." : "Waiting for everyone to finish.").font(Typo.body).foregroundStyle(Ember.ink2)
                // Scrolls sideways when the group is big, so six faces never push past a small phone's edge.
                ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(room.players) { p in
                        VStack(spacing: 8) {
                            SDFace(name: p.name, size: 58)
                                .overlay(alignment: .bottomTrailing) {
                                    Image(systemName: p.swiped || p.id == sd.meID ? "checkmark.circle.fill" : "ellipsis.circle.fill")
                                        .scaledFont(22).foregroundStyle(p.swiped || p.id == sd.meID ? Theme.primary : Color.secondary)
                                        .background(Theme.ground, in: Circle())
                                        .contentTransition(.symbolEffect(.replace))
                                }
                                .opacity(p.swiped || p.id == sd.meID ? 1 : 0.55)
                            Text(p.id == sd.meID ? String(localized: "You") : p.name).font(Typo.secondary.weight(.medium))
                        }
                    }
                }
                .padding(.horizontal, 4)
                .frame(minWidth: UIScreen.main.bounds.width - 40)
                }
                .scrollBounceBehavior(.basedOnSize)
                .sensoryFeedback(.success, trigger: room.players.filter(\.swiped).count)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let s = Int(ceil(max(0, (room.swipeEndsAt ?? sd.now) - sd.now) / 1000))
                    Text(s > 0 ? "Round closes in \(s)s" : "Counting…").font(Typo.secondary).foregroundStyle(Ember.ink2)
                        .contentTransition(.numericText(countsDown: true))
                }
                Spacer()
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
        }
    }
}

// MARK: - Finals: head to head, live votes

struct SDFinalsScreen: View {
    @EnvironmentObject var sd: Showdown

    var body: some View {
        if let room = sd.room {
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                let i = room.currentMatchIndex ?? max(0, room.matches.count - 1)
                let m = room.matches.indices.contains(i) ? room.matches[i] : nil
                let waiting = m.map { sd.now < $0.startsAt } ?? true
                VStack(spacing: 16) {
                    roundTitle(room, index: i, waiting: waiting)
                    if let m, let a = room.card(m.a), let b = room.card(m.b) {
                        if waiting, let last = lastResult(room, before: i) {
                            SDMatchResult(room: room, match: last)
                                .transition(.opacity)
                        } else if waiting, i == 0 {
                            SDLeaderboard(room: room).transition(.opacity)
                        } else {
                            SDFaceOff(match: m, a: a, b: b, live: !waiting, now: sd.now) { sd.vote($0) }
                                .transition(.opacity)
                        }
                    }
                }
                .padding(.top, 48).padding(.horizontal, Theme.margin).padding(.bottom, 12)
                .animation(.spring(duration: 0.45, bounce: 0.2), value: waiting)
            }
        }
    }

    private func lastResult(_ room: SDRoom, before i: Int) -> SDMatch? {
        i > 0 ? room.matches[i - 1] : nil
    }

    private func roundTitle(_ room: SDRoom, index i: Int, waiting: Bool) -> some View {
        let finalRound = room.matches.count == 1 || i == 2
        let name = finalRound ? String(localized: "The final") : String(localized: "Semi-final \(i + 1)")
        return VStack(spacing: 4) {
            Text(waiting && i == 0 ? String(localized: "The top four") : name).typo(.title).accessibilityAddTraits(.isHeader)
            Text(waiting ? "Get ready…" : "Tap the one you want. Everyone's voting live.")
                .font(Typo.secondary).foregroundStyle(Ember.ink2)
        }
        .frame(maxWidth: .infinity)
    }
}

/// After the swipes: who made the cut, by how many likes.
struct SDLeaderboard: View {
    let room: SDRoom
    var body: some View {
        VStack(spacing: 12) {
            ForEach(Array(room.finalists.enumerated()), id: \.element) { i, id in
                if let c = room.card(id) {
                    HStack(spacing: 16) {
                        Text("\(i + 1)").typo(.section).foregroundStyle(Theme.primaryText).frame(width: 26)
                        PlaceThumb(place: c.place, size: CGSize(width: 56, height: 56), corner: 14).frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(c.name).font(Typo.headline).lineLimit(3)
                            Text(c.line).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(2)
                        }
                        Spacer()
                        let n = room.tally[id] ?? 0
                        Text("\(n) yeses").font(Typo.secondary.weight(.semibold))
                    }
                    .padding(12)
                    .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                    .staggerIn(i, step: 0.12)
                }
            }
            let cut = room.deck.count - room.finalists.count
            if cut > 0 {
                Text("\(cut) spots are out.").font(Typo.secondary).foregroundStyle(Ember.ink2).padding(.top, 8)
            }
            Spacer()
        }
    }
}

/// Who went through, and by how much.
struct SDMatchResult: View {
    let room: SDRoom
    let match: SDMatch
    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            if let w = room.card(match.winner) {
                SpotHero(place: w.place, size: CGSize(width: 520, height: 600))
                    .frame(width: 250, height: 290)
                    .clipShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
                    .shadow(color: Ember.shadow.opacity(0.15), radius: 18, y: 10)
                Text(match.coinFlip ? "It was a tie, so we flipped a coin. This one goes through." : "Goes through, \(max(match.votesA, match.votesB)) to \(min(match.votesA, match.votesB)).")
                    .font(Typo.body).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
            }
            Spacer(); Spacer()
        }
        .sensoryFeedback(.success, trigger: match.winner)
    }
}

struct SDFaceOff: View {
    let match: SDMatch
    let a: SDCard
    let b: SDCard
    let live: Bool
    let now: Double
    var vote: (String) -> Void

    @State private var wordsHeight: [String: CGFloat] = [:]

    var body: some View {
        let total = max(1, match.endsAt - match.startsAt)
        let left = max(0, match.endsAt - now)
        VStack(spacing: 0) {
            side(a, votes: match.votesA)
            ZStack {
                Capsule().fill(Ember.ink.opacity(0.1)).frame(height: 6)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in Capsule().fill(Ember.ember).frame(width: g.size.width * left / total) }
                    }
                Image(systemName: "bolt.fill").scaledFont(22, .black, cap: 1.35).foregroundStyle(.white)
                    .frame(width: 54, height: 54).emberFill(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous), glow: false)
                    .overlay(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous).strokeBorder(Theme.ground, lineWidth: 5))
                    .accessibilityLabel("versus")
            }
            .padding(.vertical, -12)
            .zIndex(2)
            side(b, votes: match.votesB)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: match.votesA + match.votesB)
    }

    /// How far down a card its map goes: to the words, never less than two fifths. Nil until both are measured.
    static func street(_ words: CGFloat, _ padding: CGFloat, _ height: CGFloat) -> CGFloat? {
        words > 0 && height > 0 ? max(0.4, 1 - (words + padding) / height) : nil
    }

    private func side(_ c: SDCard, votes: Int) -> some View {
        let mine = match.myVote == c.id
        let decided = match.winner != nil
        let won = match.winner == c.id
        // Not switched off once you've voted: a button that's off is drawn pale, and so were your choice and the winner.
        let open = live && match.myVote == nil
        return Button { if open { vote(c.id) } } label: {
            ZStack(alignment: .bottomLeading) {
                GeometryReader { g in
                    // Room for the votes from the start, so the map doesn't move when the first one comes in.
                    PlaceThumb(place: c.place, size: CGSize(width: 720, height: 480), corner: 0, hero: true, words: 0.4, street: Self.street(max(wordsHeight[c.id] ?? 0, 64), 32, g.size.height))
                }
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        FullName(c.name, step: .title)
                        Text(c.line).font(Typo.secondary).lineLimit(2).opacity(0.85)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsHeight[c.id] = $0 }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 8) {
                        HStack(spacing: -8) {
                            ForEach(0..<min(votes, 8), id: \.self) { _ in
                                Circle().fill(.white).frame(width: 18, height: 18)
                                    .overlay(Circle().strokeBorder(c.colour, lineWidth: 3))
                                    .transition(.opacity)
                            }
                        }
                        Text("\(votes)").typo(.title).contentTransition(.numericText(value: Double(votes)))
                    }
                }
                .foregroundStyle(.white)
                .padding(16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(mine ? Ember.ember : .clear, lineWidth: 5))
            // A cream line inside the red one: on a red card without a photo, red alone doesn't show.
            .overlay(RoundedRectangle(cornerRadius: Corner.card, style: .continuous).inset(by: 5).strokeBorder(mine ? Ember.cream : .clear, lineWidth: 2))
            .overlay(alignment: .topTrailing) {
                if mine {
                    Label("Your vote", systemImage: "checkmark").scaledFont(15, .semibold).foregroundStyle(Ember.emberLo)
                        .padding(.horizontal, 12).padding(.vertical, 8).background(Ember.cream, in: Capsule()).padding(16)
                        .transition(.opacity)
                }
            }
            .opacity(decided && !won ? 0.4 : 1)
            .scaleEffect(won ? 1.02 : 1)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(c.name), \(c.line)")
        .accessibilityValue(decided ? (won ? "\(votes) votes, winner" : "\(votes) votes, out") : "\(votes) votes")
        .accessibilityAddTraits(mine ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(open ? "Votes for this one" : "")
        .allowsHitTesting(open)
        .animation(.spring(duration: 0.35, bounce: 0.35), value: votes)
        .animation(.spring(duration: 0.35, bounce: 0.35), value: mine)
    }
}

// MARK: - Winner

struct SDWinnerScreen: View {
    @EnvironmentObject var sd: Showdown
    @EnvironmentObject var store: Store
    @State private var fire = false
    @State private var sharing: ShareCardContent?
    @State private var shown = false
    /// An iPhone SE: the photo gives up room so the words never do.
    private var short: Bool { UIScreen.main.bounds.height < 700 }

    var body: some View {
        if let room = sd.room, let w = room.card(room.winner) {
            let place = w.place
            ZStack {
                Ember.char
                    .ignoresSafeArea()
                VStack(spacing: 0) {
                    Spacer(minLength: 48)
                    Text(Self.when()).kicker()
                        .opacity(shown ? 1 : 0)
                    SpotHero(place: place, size: CGSize(width: 640, height: 640), detail: place.kindLine)
                        .frame(width: short ? 260 : 320, height: short ? 240 : 340)
                        .clipShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous).strokeBorder(Ember.ember, lineWidth: 3))
                        .opacity(shown ? 1 : 0)
                        // Fireworks behind the photo, never part of the layout or in the way of a tap.
                        .background { Celebration(on: fire).frame(width: 400).allowsHitTesting(false) }
                        .padding(.vertical, 20)
                    Balanced { Text(subline(room, w)).font(Typo.body).foregroundStyle(Ember.ink2).multilineTextAlignment(.center) }
                        .padding(.horizontal, 32).padding(.top, 8).opacity(shown ? 1 : 0)
                    Spacer(minLength: 20)
                    actions(place, w)
                        .opacity(shown ? 1 : 0)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 12)
            }
            .sensoryFeedback(.success, trigger: fire)
            .task {
                // A quick fade in; the fireworks only once the screen has settled, so the two never compete.
                withAnimation(.easeOut(duration: 0.3)) { shown = true }
                try? await Task.sleep(for: .milliseconds(700))
                fire = true
            }
            .fullScreenCover(item: $sharing) { ShareComposer(content: $0) }
        } else {
            // The room came back without its winner card: never leave people stuck on a blank screen.
            ZStack {
                Ember.char.ignoresSafeArea()
                VStack(spacing: 16) {
                    Text("This game has finished").typo(.large).foregroundStyle(Ember.ink)
                    Text("We couldn't load the winner. Everyone's phone has it too.").font(Typo.body).foregroundStyle(Ember.ink2)
                        .multilineTextAlignment(.center)
                    GlassButton(title: String(localized: "Done")) { sd.close() }.frame(width: 160)
                }
                .padding(32)
            }
        }
    }

    /// "Tonight" only after 5 pm.
    static func when(_ now: Date = .now) -> String {
        let h = Calendar.current.component(.hour, from: now)
        return h < 11 ? String(localized: "This morning, you're going to") : h < 17 ? String(localized: "This afternoon, you're going to") : String(localized: "Tonight, you're going to")
    }

    private func subline(_ room: SDRoom, _ w: SDCard) -> String {
        let final = room.matches.last
        let score = final.map { String(localized: "\(max($0.votesA, $0.votesB)) to \(min($0.votesA, $0.votesB))") } ?? ""
        if final?.coinFlip == true { return String(localized: "The final was a tie, so we flipped a coin.") }
        // One voter: no score to speak of.
        if room.players.count <= 1 || (final.map { $0.votesA + $0.votesB <= 1 } ?? true) { return String(localized: "You chose this one.") }
        if let r = w.verdict, r.rawValue >= Rating.goBack.rawValue { return String(localized: "Won the final \(score). Someone here already rates it \(r.word.lowercased()).") }
        return String(localized: "Won the final \(score).")
    }

    #if APPCLIP
    @State private var getChili = false
    /// The App Clip ends here: directions to the winner, and the full app to keep it.
    private func actions(_ place: Place, _ w: SDCard) -> some View {
        VStack(spacing: 12) {
            bigButton(String(localized: "Save this spot: get Chili"), icon: "arrow.down.app.fill", filled: true) { getChili = true }
            bigButton(String(localized: "Directions"), icon: "arrow.triangle.turn.up.right.diamond.fill", filled: false) {
                mapItem(place).openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
            }
            Button { sd.close() } label: { Text("Done").frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
                .buttonStyle(.textLink)
        }
        .padding(.horizontal, Theme.margin)
        .appStoreOverlay(isPresented: $getChili) { ShareLinks.clipOverlay(.showdown) }
    }
    #else
    private func actions(_ place: Place, _ w: SDCard) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                bigButton(String(localized: "Directions"), icon: "arrow.triangle.turn.up.right.diamond.fill", filled: true) { directions(place) }
                bigButton(String(localized: "Book it"), icon: "calendar.badge.plus", filled: false) { Task { await book(place) } }
            }
            HStack(spacing: 12) {
                bigButton(String(localized: "Share"), icon: "square.and.arrow.up", filled: false) {
                    sharing = ShareCardContent(place: place, rating: w.verdict, rankLine: String(localized: "Picked with friends"),
                                               dateLine: Date.now.formatted(.dateTime.day().month(.wide).year()))
                }
                bigButton(store.isSaved(place) ? String(localized: "On your Hit list") : String(localized: "Add to Hit list"), icon: store.isSaved(place) ? "bookmark.fill" : "bookmark", filled: false) {
                    if !store.isSaved(place) { store.setHitList(place, on: true) }
                }
            }
            HStack(spacing: 12) {
                if sd.isHost {
                    Button("Play again") { Task { await sd.playAgain() } }
                }
                Button("Done") { sd.close() }
            }
            .buttonStyle(.quiet)
            .padding(.top, 8)
        }
        .padding(.horizontal, Theme.margin)
    }
    #endif

    @ViewBuilder private func bigButton(_ title: String, icon: String, filled: Bool, action: @escaping () -> Void) -> some View {
        if filled {
            Button(action: action) { Label(title, systemImage: icon) }.buttonStyle(EmberButtonStyle(height: 52, wide: true))
        } else {
            Button(action: action) { Label(title, systemImage: icon) }.buttonStyle(GlassButtonStyle(height: 52, wide: true))
        }
    }

    private func mapItem(_ p: Place) -> MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: p.coordinate))
        item.name = p.name
        return item
    }

    private func directions(_ p: Place) {
        Trips.shared.start(p)
        mapItem(p).openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }

    /// The place's own website if Apple Maps has one, otherwise a search for booking it.
    private func book(_ p: Place) async {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = p.name
        req.region = MKCoordinateRegion(center: p.coordinate, latitudinalMeters: 400, longitudinalMeters: 400)
        let found = try? await MKLocalSearch(request: req).start().mapItems.first { $0.name == p.name }
        if let url = found?.url { await UIApplication.shared.open(url); return }
        let q = "\(p.name) \(p.city) book a table".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "https://www.google.com/search?q=\(q)") { await UIApplication.shared.open(url) }
    }
}

// MARK: - Invite friends: a push to the friends you pick

struct SDInviteSheet: View {
    @EnvironmentObject var sd: Showdown
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var picked = Set<String>()
    @State private var sending = false
    @State private var note: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Poster(line: String(localized: "Who's coming?")).padding(.bottom, 16)
                    ForEach(store.friends) { f in
                        let on = picked.contains(f.id)
                        Button { if on { picked.remove(f.id) } else { picked.insert(f.id) } } label: {
                            HStack(spacing: 12) {
                                Avatar(friend: f, size: 40)
                                Text(f.name).font(.system(.body, weight: .medium)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                Image(systemName: on ? "checkmark" : "plus")
                                    .scaledFont(14, .bold, cap: 1.8).foregroundStyle(Ember.ink)
                                    .frame(width: 32, height: 32)
                                    .background { if on { Circle().fill(Ember.yes) } else { Circle().fill(Ember.ink.opacity(0.08)) } }
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .padding(.vertical, 12)
                            .overlay(alignment: .bottom) { Hairline() }
                        }
                        .buttonStyle(.row)
                        .sensoryFeedback(.selection, trigger: on)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    if let note { Text(note).scaledFont(15, cap: 1.8).foregroundStyle(Ember.mark).padding(.top, 16) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.vertical, 12)
            }
            .background(Theme.ground)
            .safeAreaInset(edge: .bottom) {
                EmberButton(title: sending ? String(localized: "Sending…") : picked.isEmpty ? String(localized: "Pick who to invite") : String(localized: "Invite \(picked.count)"), height: 52) { send() }
                    .disabled(picked.isEmpty || sending)
                    .padding(.horizontal, Theme.margin).padding(.vertical, 12).bottomGround()
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
    }

    private func send() {
        sending = true
        Task {
            do {
                try await sd.invite(Array(picked))
                store.banner = String(localized: "Invite sent")
                dismiss()
            } catch {
                // The server's own words: "Join the game first.", "The game's already started.", or too many.
                note = (error as? APIError).flatMap { if case .server(let m) = $0 { m } else { nil } } ?? String(localized: "Couldn't send just now. Try again.")
            }
            sending = false
        }
    }
}

// MARK: - The way in, from Home and Friends

/// Friends: the Showdown as a card like Clink's, with a faint giant "VS".
struct ShowdownEntryCard: View {
    @EnvironmentObject var sd: Showdown
    var onCode: (() -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Pick with friends").font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white.opacity(0.82))
            Text("Can't decide where to go?").typo(.large).foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Text("Everyone swipes, the top four fight it out, and Chili names a winner.")
                .font(.system(.body)).foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                CreamButton(title: String(localized: "Start one")) { sd.open() }
                    .zoomTile("showdown", corner: 23)
                if let onCode {
                    GlassButton(title: String(localized: "Got a code?"), height: 44, dark: true, action: onCode)
                }
            }
            .padding(.top, 8)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            Text("VS").font(Typo.fixedDisplay(170))   // design-ok: a drawing behind the words, fixed size
               .foregroundStyle(.white.opacity(0.06))
                .offset(x: 30, y: -10).accessibilityHidden(true)
        }
        .background(Ember.yes)
        .clipShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
        .sameInBothModes()
    }
}

/// While a game is being set up or joined: the bolt, breathing, and a line saying what's happening.
struct SDLoading: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var text: String
    @State private var on = false
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "bolt.fill").scaledFont(34, .black, cap: 1.35).foregroundStyle(.white)
                .frame(width: 84, height: 84).emberFill(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                .scaleEffect(on ? 1.06 : 0.94)
                .animation(.easeInOut(duration: 0.9).repeatForever(), value: on)   // design-ok: a game being set up
            Text(text).font(Typo.headline).foregroundStyle(Ember.ink2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { on = !still }
    }
}
