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
                    if sd.opening { SDLoading(text: String(localized: "Shuffling the deck…")) } else { SDStartScreen() }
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
        .overlay(alignment: .topTrailing) {
            if sd.room?.phase != .done {
                Button { sd.close() } label: {
                    Image(systemName: "xmark").scaledFont(15, .bold, cap: 1.35).foregroundStyle(Ember.ink2)
                        .frame(width: 36, height: 36).glass(Circle(), shadow: false)
                        .shadow(color: Ember.shadow.opacity(0.08), radius: 6, y: 2).tapTarget()
                }
                .accessibilityLabel("Leave the game")
                .padding(.trailing, 16).padding(.top, 6)
            }
        }
        .alert("Hmm", isPresented: Binding(get: { sd.error != nil }, set: { if !$0 { sd.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(sd.error ?? "") }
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
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Showdown").font(Typo.headline).foregroundStyle(Theme.primaryText)
                    Text("Can't decide where to go?").font(Typo.display(40)).fixedSize(horizontal: false, vertical: true)
                    Text("Everyone swipes, the top four fight it out, and Chili names a winner. About two minutes, no arguments.")
                        .font(Typo.body).foregroundStyle(Ember.ink2)
                }
                .staggerIn(0)

                SDFaceOffArt().frame(height: 210).staggerIn(1)

                VStack(spacing: 0) {
                    SDStep(n: 1, title: String(localized: "Drop in your spots"), text: String(localized: "Your hit list goes in, plus places nearby that fit the mood."))
                    SDStep(n: 2, title: String(localized: "Swipe for 15 seconds"), text: String(localized: "Everyone at once. Right if you'd go, left if not."))
                    SDStep(n: 3, title: String(localized: "Vote in the face-offs"), text: String(localized: "Top four, head to head, live. Ties go to a coin flip."))
                }
                .padding(.vertical, 6)
                .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                .staggerIn(2)

                if session.user?.displayName == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("What should we call you?").font(Typo.headline)
                        TextField("Your first name", text: $name)
                            .font(Typo.body).textContentType(.givenName)
                            .padding(14).quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                            .onChange(of: name) { _, n in sd.savedName = n.trimmingCharacters(in: .whitespaces) }
                    }
                    .staggerIn(3)
                }

                SDNearbyGames()

                SDCodeEntry().staggerIn(4)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 48)
            .padding(.bottom, 120)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: sd.busy ? String(localized: "Shuffling the deck…") : String(localized: "Start a game"), icon: "flame.fill") { Task { await sd.create() } }
                .disabled(sd.busy)
                .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 6)
                .background(Theme.ground)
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
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Got a code?").font(Typo.display(24)).tracking(-0.5)
                Text("Type a friend's code to join their game, from anywhere.").font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            ZStack {
                HStack(spacing: 8) {
                    ForEach(0..<Showdown.codeLength, id: \.self) { i in
                        let chars = Array(code)
                        Text(i < chars.count ? String(chars[i]) : "")
                            .font(Typo.display(30)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity).frame(height: 58)
                            .emberSurface(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Corner.small, style: .continuous)
                                .strokeBorder(codeFocus && i == min(chars.count, Showdown.codeLength - 1) ? Ember.c(0xF0707C) : .clear, lineWidth: 2))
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
            VStack(alignment: .leading, spacing: 10) {
                Text("Happening near you").font(Typo.display(24)).tracking(-0.5)
                ForEach(games) { g in
                    Button { Task { await sd.join(g.code) } } label: {
                        HStack(spacing: 12) {
                            SDFace(name: g.host, size: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(g.host)'s game").font(Typo.headline).foregroundStyle(Theme.ink)
                                Text("Code \(g.code)").font(Typo.secondary).foregroundStyle(Ember.ink2)
                            }
                            Spacer()
                            Text("Join").font(Typo.headline).foregroundStyle(Theme.onPrimary)
                                .padding(.horizontal, 18).padding(.vertical, 10).emberFill(Capsule())
                        }
                        .padding(14).emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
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
        HStack(alignment: .top, spacing: 14) {
            Text("\(n)").font(Typo.display(18)).foregroundStyle(Theme.primaryText)
                .frame(width: 34, height: 34).glass(Circle(), shadow: false)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.headline)
                Text(text).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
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
        HStack(spacing: -14) {
            card(picks.first, fallback: .restaurant).offset(y: bob ? -6 : 6)
            Image(systemName: "bolt.fill").scaledFont(26, .black, cap: 1.35).foregroundStyle(.white)
                .frame(width: 60, height: 60).emberFill(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous), glow: false)
                .overlay(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous).strokeBorder(Theme.ground, lineWidth: 5))
                .accessibilityLabel("versus")
                .zIndex(2)
                .scaleEffect(bob ? 1.06 : 0.96)
            card(picks.dropFirst().first, fallback: .bar).offset(y: bob ? 6 : -6)
        }
        .frame(maxWidth: .infinity)
        .onAppear { if still { return }; withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { bob = true } }
    }

    @ViewBuilder private func card(_ p: Place?, fallback: Experience) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let p {
                PlaceThumb(place: p, size: CGSize(width: 300, height: 260), corner: 0, hero: true).frame(height: 130).clipped()
                Text(p.name).font(.system(.subheadline, weight: .semibold)).lineLimit(4).minimumScaleFactor(0.75).padding(10)
            } else {
                PlaceTile(experience: fallback, corner: 0).frame(height: 130)
                Text(fallback.single).font(.system(.subheadline, weight: .semibold)).padding(10)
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
        Monogram(initial: p.initial, hue: p.hue, size: size)
            .overlay { if let ring { Circle().strokeBorder(ring, lineWidth: 3).padding(-5) } }
    }
}

// MARK: - Lobby: the code, who's in, the vibe, your picks

struct SDLobbyScreen: View {
    @EnvironmentObject var sd: Showdown
    @State private var inviting = false
    @State private var pickingCity = false
    @State private var askingStart = false
    @Environment(\.scenePhase) private var scene
    @ObservedObject private var nearby = Nearby.shared
    @StateObject private var faceTime = GroupStateObserver()

    var body: some View {
        if let room = sd.room {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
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
                .padding(.horizontal, Theme.margin)
                .padding(.top, 48)
                .padding(.bottom, 130)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { bottom(room) }
            .onAppear { nearby.browse() }
            .task { await sd.updateHere() }
            .onChange(of: scene) { _, p in if p == .active { Task { await sd.updateHere() } } }
            .sheet(isPresented: $pickingCity) { CityPicker(current: room.city?.name) { c in await sd.setCity(c) }.presentationDetents([.medium, .large]).presentationBackground(Theme.ground) }
            .sheet(isPresented: $inviting) { SDInviteSheet().presentationDetents([.medium, .large]).presentationBackground(Theme.ground) }
            .animation(.easeInOut(duration: 0.25), value: room.players.count == 1)
            .animation(.easeInOut(duration: 0.25), value: nearby.games)
        } else {
            SDLoading(text: String(localized: "Shuffling the deck…"))
        }
    }

    private func header(_ room: SDRoom) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Showdown").kicker()
            Text(room.players.count == 1 ? "Can't decide where to go?" : "Where are we going?")
                .font(Typo.display(38)).tracking(-1).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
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
                    VStack(alignment: .leading, spacing: 1) {
                        Text("This Showdown is for").font(Typo.secondary).foregroundStyle(Ember.ink2)
                        Text(city.name).font(Typo.display(24)).tracking(-0.5).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.7)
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
                        Text("Not everyone's in \(city.name)").font(Typo.headline).foregroundStyle(Ember.ink)
                        Text("\(awayLine(room)) Every spot will be in \(city.name). Play for \(city.name) anyway?")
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
                    Text("My code").font(Typo.headline).foregroundStyle(Theme.primaryText)
                    Text("Friends type this under Got a code and land in your game, wherever they are. It never changes.")
                        .font(Typo.caption).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                } else {
                    Text(sd.host.map { "\($0.name)'s game" } ?? "This game").font(Typo.headline).foregroundStyle(Theme.primaryText)
                    Text(sd.isHost ? "Friends type this under Got a code to join, wherever they are." : "Pass this code on to bring more people in.")
                        .font(Typo.caption).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                }
            }
            HStack(spacing: 6) {
                ForEach(Array(room.code.enumerated()), id: \.offset) { i, ch in
                    // Flexible: six fixed 62 pt boxes came to 412 pt, wider than a phone, and pushed the whole lobby off-screen.
                    Text(String(ch)).font(Typo.display(44)).hotText()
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
                        .buttonStyle(EmberButtonStyle(height: 48, wide: true))
                }
                HStack(spacing: 10) {
                    ShareLink(item: url, message: Text("Where are we going? Join my Chili Showdown, code \(room.code)")) {
                        Label("Send link", systemImage: "paperplane.fill").lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .buttonStyle(GlassButtonStyle(height: 48, wide: true))
                    if faceTime.isEligibleForGroupSession {
                        Button { Task { await sd.shareOnFaceTime() } } label: {
                            Label("SharePlay", systemImage: "shareplay").lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .buttonStyle(GlassButtonStyle(height: 48, wide: true))
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .emberSurface(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
    }

    private func players(_ room: SDRoom) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(room.players.count == 1 ? "Just you so far" : "\(room.players.count) in the game").font(Typo.display(24)).tracking(-0.5)
                Spacer()
                Text(deckLine(room)).font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(room.players) { p in
                        VStack(spacing: 6) {
                            SDFace(name: p.name, size: 56, ring: p.id == room.hostId ? Ember.c(0xF0707C) : nil)
                            Text(p.id == sd.meID ? String(localized: "You") : p.name).font(Typo.caption.weight(.medium)).lineLimit(1)
                            Text(p.away == true ? (p.city ?? String(localized: "Away")) : p.offered == 0 ? String(localized: "Picking…") : String(localized: "\(p.offered) in")).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
                        }
                        .frame(width: 68)
                        .transition(.opacity)
                    }
                    VStack(spacing: 6) {
                        Circle().fill(Ember.wash)
                            .frame(width: 56, height: 56)
                            .overlay(Image(systemName: "plus").scaledFont(18, .semibold, cap: 1.35).foregroundStyle(Ember.ink2))
                        Text("Waiting").font(Typo.caption).foregroundStyle(Ember.ink2)
                    }
                    .frame(width: 68)
                }
                .padding(.vertical, 6).padding(.horizontal, 2)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: room.players.count)
        // Covers for the first cards, as soon as the deck is known, so the first swipes show photos.
        .task(id: room.deck.count) { await PlaceImages.shared.prefetchCovers(room.deck.prefix(4).map(\.place)) }
    }

    private func deckLine(_ room: SDRoom) -> String {
        let n = min(12, room.players.map(\.offered).reduce(0, +) + room.nearbyCount)
        return n == 0 ? String(localized: "Deck's empty") : String(localized: "\(n) spots in the deck")
    }

    @ViewBuilder private func vibes(_ room: SDRoom) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("What's the mood?").font(Typo.display(24)).tracking(-0.5)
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
                    Text("Stack the deck").font(Typo.display(24)).tracking(-0.5)
                    Spacer()
                    if !sd.pickable.isEmpty { Text("\(sd.myPicks.count) of 8 in").font(Typo.secondary).foregroundStyle(Ember.ink2) }
                }
                if !sd.pickable.isEmpty {
                    Text("Tick spots from your list to sneak them into the game. Everyone still swipes, so no promises.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            if sd.pickable.isEmpty {
                Text("Nothing on your list to sneak in yet. Save spots you want to try and you can stack the deck next time.")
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
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(4).minimumScaleFactor(0.75)
                                    Text(Store.shared.visited(p) ? String(localized: "Been, \(p.subtitle)") : p.subtitle).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: on ? "checkmark" : "plus")
                                    .scaledFont(14, .bold, cap: 1.8).foregroundStyle(Ember.ink)
                                    .frame(width: 32, height: 32)
                                    .background { if on { Circle().fill(Ember.fill) } else { Circle().fill(Ember.ink.opacity(0.08)) } }
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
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
                PrimaryButton(title: room.players.count == 1 ? String(localized: "Start anyway") : String(localized: "Start the showdown"), icon: "flame.fill") { if unsettled(room) { askingStart = true } else { Task { await sd.start() } } }
                    .disabled(sd.busy)
                    .confirmationDialog(room.city.map { "Not everyone's in \($0.name). Play for \($0.name) anyway?" } ?? "Not everyone's in the same city. Play for it anyway?", isPresented: $askingStart, titleVisibility: .visible) {
                        Button("Play anyway") { playAnyway(room); Task { await sd.start() } }
                        Button("Change city") { pickingCity = true }
                    }
                if room.players.count == 1 {
                    Text("Works solo too, but it's better with company.").font(Typo.caption).foregroundStyle(Ember.ink2)
                }
            } else {
                HStack(spacing: 10) {
                    SDDots()
                    Text(sd.host.map { "Waiting for \($0.name) to start" } ?? "Waiting for the host to start").font(Typo.headline).foregroundStyle(Ember.ink)
                }
                .frame(maxWidth: .infinity, minHeight: 52)
                .glass(Capsule(), shadow: false)
            }
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 6)
        .background(Theme.ground)
    }
}

/// Three dots that fade in and out while we wait on someone. Nothing moves, so Reduce Motion keeps them.
struct SDDots: View {
    @State private var on = false
    var color: Color = Theme.primary
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(color).frame(width: 7, height: 7)
                    .opacity(on ? 1 : 0.25)
                    .animation(.easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.2), value: on)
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
            VStack(spacing: 18) {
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
                HStack(spacing: 22) {
                    swipeButton(icon: "xmark", label: String(localized: "Nah"), color: Color.secondary) { if let c = left.first { decide(c, false) } }
                    swipeButton(icon: "heart.fill", label: String(localized: "I'd go"), color: Theme.primary) { if let c = left.first { decide(c, true) } }
                }
                .padding(.bottom, 10)
            }
            .padding(.top, 52)
            .sensoryFeedback(.impact(weight: .medium), trigger: sd.swipedIDs.count)
            // The next few cards' photos, fetched while this one is up.
            .task(id: left.first?.id) { await PlaceImages.shared.prefetchCovers(left.prefix(4).map(\.place)) }
        }
    }

    private var hint: CGFloat { max(-1, min(1, drag.width / 120)) }

    private func header(_ room: SDRoom) -> some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            let leftMs = max(0, (room.swipeEndsAt ?? sd.now) - sd.now)
            let total = max(swipeTotal, leftMs, 1000)
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Ember.ink.opacity(0.1), lineWidth: 6)
                    Circle().trim(from: 0, to: leftMs / total)
                        .stroke(leftMs < 8000 ? AnyShapeStyle(Ember.fill) : AnyShapeStyle(Ember.ink), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.2), value: leftMs)
                    Text("\(Int(ceil(leftMs / 1000)))").font(Typo.display(20)).contentTransition(.numericText(countsDown: true))
                }
                .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Would you go?").font(Typo.display(26))
                    Text("\(min(sd.swipedIDs.count + 1, room.deck.count)) of \(room.deck.count) · \(loc(room.vibe))").font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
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
            VStack(spacing: 6) {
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
    let card: SDCard
    /// -1 (leaning nah) to 1 (leaning yes), while dragging.
    var hint: CGFloat = 0
    /// Cards waiting underneath show only their picture, so nothing peeks through or stacks up.
    var top = true

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottomLeading) {
                Color(uiColor: UIColor(hex: 0x1E1A16))   // solid, so the card underneath never shows through
                // A real photo, or the designed art: never a map or a car park. Kept under the paid-photo size.
                PlaceThumb(place: card.place, size: CGSize(width: min(560, g.size.width * 2), height: min(560, g.size.width * 2) * g.size.height / max(1, g.size.width)), corner: 0, hero: true)
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 8) {
                    if !top { EmptyView() } else if !card.from.isEmpty {
                        Label(fromLine, systemImage: "bookmark.fill").scaledFont(14, .semibold)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .glass(Capsule(), dark: true, shadow: false)
                    } else {
                        Label("Nearby", systemImage: "location.fill").scaledFont(14, .semibold)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .glass(Capsule(), dark: true, shadow: false)
                    }
                    Text(card.name).font(Typo.display(32)).lineLimit(2).minimumScaleFactor(0.7)
                    if let had = card.had {
                        Label(had, systemImage: "fork.knife").font(Typo.secondary).lineLimit(2)
                    }
                    HStack(spacing: 8) {
                        Text(card.line).font(Typo.secondary.weight(.medium)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        if let r = card.verdict {
                            HStack(spacing: 5) {
                                RatingMark(rating: r, size: 16)
                                Text(r.word).font(.system(.subheadline, weight: .semibold)).lineLimit(1).fixedSize()
                            }
                            .padding(.horizontal, 9).padding(.vertical, 4).background(.white.opacity(0.18), in: Capsule())
                        }
                    }
                }
                .foregroundStyle(.white)
                .sameInBothModes()   // white words on the picture need the dark glass, in light mode too
                .padding(20)
                .opacity(top ? 1 : 0)
            }
            .overlay(alignment: .top) {
                // What it is, always: the kind of spot and its cuisine, so nobody swipes blind.
                HStack(spacing: 6) {
                    card.experience.glyph(color: card.experience.onColor).frame(width: 14, height: 14)
                    Text([card.experience.single, card.cuisine].compactMap { $0.map(loc) }.joined(separator: " · "))
                }
                .scaledFont(14, .semibold).foregroundStyle(card.experience.onColor)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(card.experience.color, in: Capsule())
                .padding(.top, 16)
                .opacity(top && hint == 0 ? 1 : 0)
            }
            .overlay(alignment: .topLeading) { stamp("YES", Theme.primary).opacity(Double(max(0, hint))) }
            .overlay(alignment: .topTrailing) { stamp("NAH", Color(uiColor: UIColor(hex: 0x5E554D))).opacity(Double(max(0, -hint))) }
            .clipShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous).strokeBorder(Ember.c(0xF0707C), lineWidth: 3).opacity(Double(max(0, hint))))
            .shadow(color: Ember.glow.opacity(0.7 * Double(max(0, hint))), radius: 24)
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
            .padding(.horizontal, 18).frame(height: 42)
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
            VStack(spacing: 26) {
                Spacer()
                Text("Votes are in.").font(Typo.display(36))
                Text(room.players.count <= 1 ? "Tallying your picks." : "Waiting on the slowpokes.").font(Typo.body).foregroundStyle(Ember.ink2)
                // Scrolls sideways when the group is big, so six faces never push past a small phone's edge.
                ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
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
                            Text(p.id == sd.meID ? String(localized: "You") : p.name).font(Typo.caption.weight(.medium))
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
                VStack(spacing: 14) {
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
                .padding(.top, 52).padding(.horizontal, 16).padding(.bottom, 10)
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
            Text(waiting && i == 0 ? String(localized: "The top four") : name).font(Typo.display(30)).accessibilityAddTraits(.isHeader)
            Text(waiting ? "Get ready…" : "Tap the one you want. Everyone's voting live.")
                .font(Typo.secondary).foregroundStyle(Ember.ink2)
            if !waiting {
                FirstUseHint("showdown", String(localized: "Pick the one you'd go back to.")).fixedSize().padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// After the swipes: who made the cut, by how many likes.
struct SDLeaderboard: View {
    let room: SDRoom
    var body: some View {
        VStack(spacing: 10) {
            ForEach(Array(room.finalists.enumerated()), id: \.element) { i, id in
                if let c = room.card(id) {
                    HStack(spacing: 14) {
                        Text("\(i + 1)").font(Typo.display(24)).tracking(-0.5).foregroundStyle(Theme.primaryText).frame(width: 26)
                        PlaceThumb(place: c.place, size: CGSize(width: 56, height: 56), corner: 14).frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name).font(Typo.headline).lineLimit(3)
                            Text(c.line).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(2)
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
                Text("\(cut) spots didn't make it. Brutal.").font(Typo.secondary).foregroundStyle(Ember.ink2).padding(.top, 6)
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
                PlaceThumb(place: w.place, size: CGSize(width: 220, height: 220), corner: 30, hero: true)
                    .frame(width: 220, height: 220)
                    .shadow(color: Ember.shadow.opacity(0.15), radius: 18, y: 10)
                Text(w.name).font(Typo.display(30)).multilineTextAlignment(.center)
                Text(match.coinFlip ? "Dead heat. The coin flip says this one goes through." : "Goes through, \(max(match.votesA, match.votesB)) to \(min(match.votesA, match.votesB)).")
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

    var body: some View {
        let total = max(1, match.endsAt - match.startsAt)
        let left = max(0, match.endsAt - now)
        VStack(spacing: 0) {
            side(a, votes: match.votesA)
            ZStack {
                Capsule().fill(Ember.ink.opacity(0.1)).frame(height: 6)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in Capsule().fill(Ember.fill).frame(width: g.size.width * left / total).shadow(color: Ember.glow.opacity(0.6), radius: 6) }
                    }
                Image(systemName: "bolt.fill").scaledFont(22, .black, cap: 1.35).foregroundStyle(.white)
                    .frame(width: 54, height: 54).emberFill(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous), glow: false)
                    .overlay(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous).strokeBorder(Theme.ground, lineWidth: 5))
                    .accessibilityLabel("versus")
            }
            .padding(.vertical, -10)
            .zIndex(2)
            side(b, votes: match.votesB)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: match.votesA + match.votesB)
    }

    private func side(_ c: SDCard, votes: Int) -> some View {
        let mine = match.myVote == c.id
        let decided = match.winner != nil
        let won = match.winner == c.id
        return Button { vote(c.id) } label: {
            ZStack(alignment: .bottomLeading) {
                PlaceThumb(place: c.place, size: CGSize(width: 360, height: 240), corner: 0, hero: true)
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(c.name).font(Typo.display(26)).lineLimit(2).minimumScaleFactor(0.7)
                        Text(c.line).font(Typo.secondary).lineLimit(2).opacity(0.85)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 6) {
                        HStack(spacing: -8) {
                            ForEach(0..<min(votes, 8), id: \.self) { _ in
                                Circle().fill(.white).frame(width: 18, height: 18)
                                    .overlay(Circle().strokeBorder(c.colour, lineWidth: 3))
                                    .transition(.opacity)
                            }
                        }
                        Text("\(votes)").font(Typo.display(34)).contentTransition(.numericText(value: Double(votes)))
                    }
                }
                .foregroundStyle(.white)
                .padding(18)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(mine ? Ember.c(0xF0707C) : .clear, lineWidth: 5).shadow(color: Ember.glow.opacity(mine ? 0.8 : 0), radius: 14))
            .overlay(alignment: .topTrailing) {
                if mine {
                    Label("Your vote", systemImage: "checkmark").scaledFont(14, .semibold).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 6).emberFill(Capsule()).padding(14)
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
        .accessibilityHint(live && match.myVote == nil ? "Votes for this one" : "")
        .disabled(!live || match.myVote != nil)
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
                // The glow sits in an overlay so its 520pt circle never widens the screen's layout.
                Ember.char.overlay { Circle().fill(Ember.glow.opacity(0.5)).frame(width: 520, height: 520).blur(radius: 120).offset(y: -120) }
                    .ignoresSafeArea()
                VStack(spacing: 0) {
                    Spacer(minLength: 40)
                    Text(Self.when()).kicker()
                        .opacity(shown ? 1 : 0)
                    PlaceThumb(place: place, size: CGSize(width: 520, height: 600), corner: 30, hero: true)
                        .frame(width: short ? 190 : 250, height: short ? 200 : 290)
                        .overlay(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous).strokeBorder(Ember.c(0xF0707C), lineWidth: 3))
                        .shadow(color: Ember.glow.opacity(0.7), radius: 30)
                        .opacity(shown ? 1 : 0)
                        // Fireworks behind the photo, never part of the layout or in the way of a tap.
                        .background { Celebration(on: fire).frame(width: 400).allowsHitTesting(false) }
                        .padding(.vertical, 22)
                    Text(w.name).font(Typo.display(44)).tracking(-1.2).hotText().multilineTextAlignment(.center)
                        .lineLimit(3).minimumScaleFactor(0.6)
                        .padding(.horizontal, 20).opacity(shown ? 1 : 0)
                    Text(subline(room, w)).font(Typo.body).foregroundStyle(Ember.ink2)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 30).padding(.top, 6).opacity(shown ? 1 : 0)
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
                    Text("That's a wrap").font(Typo.display(36)).foregroundStyle(Ember.ink)
                    Text("We couldn't load the winner. Everyone's phone has it too.").font(Typo.body).foregroundStyle(Ember.ink2)
                        .multilineTextAlignment(.center)
                    GlassButton(title: String(localized: "Done")) { sd.close() }.frame(width: 160)
                }
                .padding(30)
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
        if final?.coinFlip == true { return String(localized: "Won the final on a coin flip. Fate has spoken.") }
        // One voter: no score to speak of.
        if room.players.count <= 1 || (final.map { $0.votesA + $0.votesB <= 1 } ?? true) { return String(localized: "Your call. No take-backs.") }
        if let r = w.verdict, r.rawValue >= Rating.goBack.rawValue { return String(localized: "Won the final \(score). Someone here already rates it \(r.word.lowercased()).") }
        return String(localized: "Won the final \(score). No take-backs.")
    }

    #if APPCLIP
    @State private var getChili = false
    /// The App Clip ends here: directions to the winner, and the full app to keep it.
    private func actions(_ place: Place, _ w: SDCard) -> some View {
        VStack(spacing: 10) {
            bigButton(String(localized: "Save this spot: get Chili"), icon: "arrow.down.app.fill", filled: true) { getChili = true }
            bigButton(String(localized: "Directions"), icon: "arrow.triangle.turn.up.right.diamond.fill", filled: false) {
                mapItem(place).openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
            }
            HStack {
                Spacer()
                Button("Done") { sd.close() }
            }
            .buttonStyle(.textLink)
            .padding(.horizontal, 8).padding(.top, 6)
        }
        .padding(.horizontal, 16)
        .appStoreOverlay(isPresented: $getChili) { ShareLinks.clipOverlay(.showdown) }
    }
    #else
    private func actions(_ place: Place, _ w: SDCard) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                bigButton(String(localized: "Directions"), icon: "arrow.triangle.turn.up.right.diamond.fill", filled: true) { directions(place) }
                bigButton(String(localized: "Book it"), icon: "calendar.badge.plus", filled: false) { Task { await book(place) } }
            }
            HStack(spacing: 10) {
                bigButton(String(localized: "Share"), icon: "square.and.arrow.up", filled: false) {
                    sharing = ShareCardContent(place: place, rating: w.verdict, rankLine: String(localized: "Won our Chili Showdown"),
                                               dateLine: Date.now.formatted(.dateTime.day().month(.wide).year()))
                }
                bigButton(store.isSaved(place) ? String(localized: "On your list") : String(localized: "Save it"), icon: store.isSaved(place) ? "bookmark.fill" : "bookmark", filled: false) {
                    if !store.isSaved(place) { store.setHitList(place, on: true) }
                }
            }
            HStack {
                if sd.isHost {
                    Button("Play again") { Task { await sd.playAgain() } }
                }
                Spacer()
                Button("Done") { sd.close() }
            }
            .buttonStyle(.textLink)
            .padding(.horizontal, 8).padding(.top, 6)
        }
        .padding(.horizontal, 16)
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
                    Poster(kicker: String(localized: "Showdown"), line: String(localized: "Who's coming?"), size: 34).padding(.bottom, 16)
                    ForEach(store.friends) { f in
                        let on = picked.contains(f.id)
                        Button { if on { picked.remove(f.id) } else { picked.insert(f.id) } } label: {
                            HStack(spacing: 12) {
                                Avatar(friend: f, size: 40)
                                Text(f.name).font(.system(.body, weight: .medium)).foregroundStyle(Ember.ink).lineLimit(1)
                                Spacer()
                                Image(systemName: on ? "checkmark" : "plus")
                                    .scaledFont(14, .bold, cap: 1.8).foregroundStyle(Ember.ink)
                                    .frame(width: 32, height: 32)
                                    .background { if on { Circle().fill(Ember.fill) } else { Circle().fill(Ember.ink.opacity(0.08)) } }
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .padding(.vertical, 10)
                            .overlay(alignment: .bottom) { Hairline() }
                        }
                        .buttonStyle(.row)
                        .sensoryFeedback(.selection, trigger: on)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    if let note { Text(note).scaledFont(14, cap: 1.8).foregroundStyle(Ember.link).padding(.top, 14) }
                }
                .padding(.horizontal, Theme.margin).padding(.vertical, 12)
            }
            .background(Theme.ground)
            .safeAreaInset(edge: .bottom) {
                EmberButton(title: sending ? String(localized: "Sending…") : picked.isEmpty ? String(localized: "Pick who to invite") : String(localized: "Invite \(picked.count)"), height: 52) { send() }
                    .disabled(picked.isEmpty || sending)
                    .padding(.horizontal, Theme.margin).padding(.vertical, 8)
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

/// Friends: the Showdown as a full-bleed wine band with a faint giant "VS".
struct ShowdownEntryCard: View {
    @EnvironmentObject var sd: Showdown
    var onCode: (() -> Void)? = nil
    /// The last thing on the page: the red runs on under the tab bar and deepens to the bottom of the screen.
    var closing = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Showdown").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.saffronText)
            Text("Can't decide where to go?").font(Typo.display(36)).tracking(-1.1).foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Text("Everyone swipes, the top four fight it out, and Chili names a winner.")
                .font(.system(.body)).foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                CreamButton(title: String(localized: "Start one")) { sd.open() }
                    .zoomTile("showdown", corner: 23)
                if let onCode {
                    GlassButton(title: String(localized: "Got a code?"), height: 46, dark: true, action: onCode)
                }
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, Theme.margin).padding(.top, 36).padding(.bottom, closing ? 64 : 36)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            Text("VS").font(Typo.fixedDisplay(170)).tracking(-8).foregroundStyle(.white.opacity(0.06))
                .offset(x: 30, y: -10).accessibilityHidden(true)
        }
        .background {
            Ember.band
                .overlay {
                    if closing {
                        LinearGradient(stops: [.init(color: .clear, location: 0.45), .init(color: Ember.bandA, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                }
        }
        .clipped()
        .sameInBothModes()
    }
}

/// While a game is being set up or joined: the bolt, breathing, and a line saying what's happening.
struct SDLoading: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var text: String
    @State private var on = false
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "bolt.fill").scaledFont(34, .black, cap: 1.35).foregroundStyle(.white)
                .frame(width: 84, height: 84).emberFill(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                .scaleEffect(on ? 1.06 : 0.94)
                .animation(.easeInOut(duration: 0.9).repeatForever(), value: on)
            Text(text).font(Typo.headline).foregroundStyle(Ember.ink2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { on = !still }
    }
}
