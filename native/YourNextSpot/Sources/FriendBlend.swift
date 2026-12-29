import SwiftUI
import CoreLocation

// MARK: - Recommend with friends in: places that suit all of you (POST /friends/together).
// Only friends who share their visits count. Nothing is stored and nothing is sent to them.

@MainActor
enum Together {
    struct Love: Decodable, Hashable {
        let id: String
        let verdict: Int?
        init(id: String, verdict: Int?) { self.id = id; self.verdict = verdict }
        private enum K: String, CodingKey { case id, verdict }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            id = Together.idString(c, .id) ?? ""
            verdict = try? c.decodeIfPresent(Int.self, forKey: .verdict)
        }
    }

    struct Pick: Decodable, Identifiable {
        let place: Place
        let why: String
        /// Friend ids, or "me".
        let wants: [String]
        let loved: [Love]
        let been: Bool
        var id: String { place.id }

        init(place: Place, why: String, wants: [String] = [], loved: [Love] = [], been: Bool = false) {
            self.place = place; self.why = why; self.wants = wants; self.loved = loved; self.been = been
        }
        private enum K: String, CodingKey { case place, why, wants, loved, been }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            place = try c.decode(PlaceDTO.self, forKey: .place).place
            why = (try? c.decodeIfPresent(String.self, forKey: .why)) ?? ""
            wants = ((try? c.decodeIfPresent([Lossy<IDish>].self, forKey: .wants)) ?? []).compactMap(\.value?.id)
            loved = ((try? c.decodeIfPresent([Lossy<Love>].self, forKey: .loved)) ?? []).compactMap(\.value).filter { !$0.id.isEmpty }
            been = (try? c.decodeIfPresent(Bool.self, forKey: .been)) ?? false
        }
        /// Everyone this pick is about, wants first, without repeats.
        var people: [String] {
            var seen = Set<String>()
            return (wants + loved.map(\.id)).filter { seen.insert($0).inserted }
        }
    }

    /// A string or a number, as an id.
    private struct IDish: Decodable {
        let id: String
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let s = try? c.decode(String.self) { id = s } else { id = String(try c.decode(Int.self)) }
        }
    }
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }
    fileprivate nonisolated static func idString<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ k: K) -> String? {
        if let s = try? c.decodeIfPresent(String.self, forKey: k) { return s }
        if let n = try? c.decodeIfPresent(Int.self, forKey: k) { return String(n) }
        return nil
    }

    private struct Out: Decodable {
        let picks: [Pick]
        private enum K: String, CodingKey { case picks }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            picks = ((try? c.decodeIfPresent([Lossy<Pick>].self, forKey: .picks)) ?? []).compactMap(\.value)
        }
    }
    private struct Body: Encodable {
        let friendIds: [String]
        let kind: String?
        let lat: Double?
        let lng: Double?
        let city: String?
    }

    /// What the server would pick for you and these friends, best first. Nil when it can't answer.
    static func picks(friends ids: [String], kind: Experience?, at c: CLLocationCoordinate2D) async -> [Pick]? {
        guard !ids.isEmpty, API.token != nil, !AppConfig.demo else { return nil }
        let body = Body(friendIds: Array(ids.prefix(8)), kind: kind?.rawValue, lat: (c.latitude * 100).rounded() / 100, lng: (c.longitude * 100).rounded() / 100, city: nil)
        return (try? await API.call("POST", "/friends/together", body: body, timeout: 20) as Out)?.picks
    }
}

// MARK: - Picking friends: a face with a ring and a tick when chosen (Recommend and crews)

extension View {
    /// A face you can pick: full colour once it's in, faded until then, so nobody looks picked who isn't.
    func pickedFace(_ on: Bool) -> some View { opacity(on ? 1 : 0.45).saturation(on ? 1 : 0.6) }
}

struct FriendPickFace: View {
    let friend: Friend
    let on: Bool
    var size: CGFloat = 58
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Avatar(friend: friend, size: size).pickedFace(on)
                    .overlay(Circle().strokeBorder(on ? Ember.ember : Color.clear, lineWidth: 3).padding(-4))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "checkmark.circle.fill").scaledFont(20, .semibold, cap: 1.3)
                            .foregroundStyle(.white, Ember.ember)
                            .background(Circle().fill(Theme.ground).padding(4))
                            .offset(x: 4, y: 4)
                            .opacity(on ? 1 : 0)
                    }
                    .padding(4)
                Text(friend.name.split(separator: " ").first.map(String.init) ?? friend.name)
                    .font(.system(.footnote, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? Ember.ink : Ember.ink2)
                    .lineLimit(1)
            }
            .frame(minWidth: size + 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(friend.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
