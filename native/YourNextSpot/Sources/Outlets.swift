import SwiftUI

/// One restaurant, café or bar with several locations ("outlets"). Each outlet stays its own spot on the map, with its
/// own visits and area, but your ranking, your spot count and recommendations count the brand once.
enum Outlet {
    /// The brand: the name without branch suffixes ("@ Amoy St", "(Outram)", " - Tanjong Pagar"), a leading "the",
    /// punctuation or case, within one city. Same key, same brand.
    static func key(_ p: Place) -> String { p.cityKey.lowercased() + "|" + brandName(p.name) }

    static func brandName(_ name: String) -> String {
        var n = name.lowercased()
        for sep in [" @ ", "@", " - ", " – ", " — ", " | "] {
            if let r = n.range(of: sep), r.lowerBound > n.startIndex { n = String(n[..<r.lowerBound]) }
        }
        n = n.replacingOccurrences(of: #"\s*\([^)]*\)\s*"#, with: " ", options: .regularExpression)
        if n.hasPrefix("the ") { n.removeFirst(4) }
        n = String(n.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }.map(Character.init))
        return n.split(separator: " ").joined(separator: " ")
    }

    static func same(_ a: Place, _ b: Place) -> Bool { a.id == b.id || key(a) == key(b) }
}

extension Store {
    /// The brand's other locations you've been to or saved.
    func otherOutlets(of p: Place) -> [Place] {
        let k = Outlet.key(p)
        return places.filter { $0.id != p.id && Outlet.key($0) == k }
    }
}

/// Spot page: "Also at Outram · been once", a tap away.
struct OtherOutlets: View {
    let place: Place
    @EnvironmentObject var store: Store
    var body: some View {
        let others = store.otherOutlets(of: place)
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Also at").font(Typo.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(others) { o in
                    NavigationLink(value: Route.place(o)) {
                        HStack(spacing: 10) {
                            Image(systemName: "mappin.circle.fill").font(.system(size: 20)).foregroundStyle(place.experience.color)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(o.area.ifEmpty(o.name)).font(Typo.headline).foregroundStyle(Theme.ink)
                                let n = store.visits(at: o).count
                                Text(n == 0 ? "On your list" : n == 1 ? "You've been once" : "You've been \(n)×").font(Typo.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
    }
}
