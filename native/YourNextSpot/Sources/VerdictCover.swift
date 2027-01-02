import SwiftUI

// MARK: - The verdict's card
//
// The finished card after a log (MomentView) and the card you share (ShareCardView) are the same picture: your photo, going
// over into the verdict's colour, and on that colour the verdict, the name and where it is.

/// The colour of the whole card. With no photo on it, lit from the top right.
struct VerdictGround: View {
    let ground: Color, foot: Color
    var lit = false
    /// How far down it stays one colour, and where the deeper one is reached.
    var from = 0.62, to = 0.86
    init(rating: Rating?, paint: Color? = nil, lit: Bool = false) {
        ground = paint ?? (rating ?? .obsessed).ground
        foot = paint.map { $0.mix(with: .black, by: 0.24) } ?? (rating ?? .obsessed).foot
        self.lit = lit
    }
    var body: some View {
        LinearGradient(stops: [.init(color: ground, location: from), .init(color: foot, location: to)], startPoint: .top, endPoint: .bottom)
            .overlay {
                if lit {
                    EllipticalGradient(colors: [.white.opacity(0.16), .white.opacity(0)], center: UnitPoint(x: 0.9, y: -0.06), startRadiusFraction: 0, endRadiusFraction: 0.9)
                }
            }
            .accessibilityHidden(true)
    }
}

/// The photo's foot, going over into the card's colour. A deep colour comes up out of the dark: straight over a bright photo
/// it turned pink. A pale one goes straight over, and quickly.
struct VerdictFade: View {
    let ground: Color
    let pale: Bool
    /// How much of the photo's foot words may stand on: the colour is solid, or as good as, from there down.
    static func solid(_ pale: Bool) -> CGFloat { pale ? 24 : 40 }
    private var stops: [Gradient.Stop] {
        func s(_ dark: Double, _ a: Double, _ at: Double) -> Gradient.Stop { .init(color: ground.mix(with: .black, by: dark).opacity(a), location: at) }
        return pale ? [s(0, 0, 0), s(0, 0.1, 0.26), s(0, 0.45, 0.48), s(0, 0.85, 0.66), s(0, 0.97, 0.76), s(0, 1, 0.84)]
            : [s(0.72, 0, 0), s(0.72, 0.12, 0.14), s(0.72, 0.42, 0.34), s(0.72, 0.74, 0.52), s(0.52, 0.92, 0.66), s(0.22, 0.99, 0.82), s(0, 1, 0.96)]
    }
    var body: some View {
        LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
            .frame(height: pale ? 170 : 210).frame(maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The shape a picture was taken in.
enum PictureShape {
    /// Width over height. Never narrower than 9 by 16, or wider than a film.
    static func ratio(_ i: UIImage) -> CGFloat { i.size.height > 0 ? min(1.78, max(0.5625, i.size.width / i.size.height)) : 1 }
}

/// A photo filling its frame.
struct CoverPhoto: View {
    let image: UIImage
    let size: CGSize
    var body: some View {
        Image(uiImage: image).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped().accessibilityHidden(true)
    }
}

/// Who owes whom over this visit's bill, once somebody has said who paid. Nil when there's nothing left between you.
struct BillBetween {
    /// The one friend it's with (TabKey). Nil when several owe you.
    let key: String?
    let name: String
    let friend: Friend?
    let youOwe: Bool
    let amount: String
    let total: String
    let half: Bool
    let people: Int

    @MainActor init?(_ v: Visit) {
        let o = v.outingId.flatMap { OutingStore.shared.byId[$0] }
        guard !v.isJustMe, v.clearBill != true, let bill = v.bill ?? o?.bill, bill.problem == nil, let by = v.paidBy ?? o?.paidBy, !by.isEmpty else { return nil }
        let country = v.place.country, me = TabKey.me, back = Set(o?.paid ?? [])
        func key(_ p: OutingBill.Part) -> String { p.userId == nil && p.name == nil || p.userId == "me" ? me : TabKey.of(userId: p.userId, name: p.name) }
        let shares = zip(bill.parts, bill.amounts(digits: Currency.digits(bill.currency, country: country))).map { (part: $0, key: key($0), amount: $1) }
        func money(_ x: Double) -> String { Money.exact(bill.currency, x, country: country) }
        /// A face and a first name, from who came.
        func who(_ k: String, _ p: OutingBill.Part?) -> (String, Friend?) {
            let f = o?.people.first { "u:" + $0.id == k }?.friend ?? Store.shared.friends.first { "u:" + $0.id == k }
            return (f.map { FirstName.of($0.name) } ?? p?.name.map(OutingBillCard.shown) ?? "", f)
        }
        total = money(bill.total); half = bill.mode == .even && shares.count == 2
        if by == me {
            let left = shares.filter { $0.key != me && $0.amount > 0 && !back.contains($0.key) }
            guard let one = left.first else { return nil }
            youOwe = false; people = left.count; amount = money(left.reduce(0) { $0 + $1.amount })
            if left.count == 1 { (name, friend) = who(one.key, one.part); self.key = one.key } else { name = ""; friend = nil; self.key = nil }
            if left.count == 1, name.isEmpty { return nil }
        } else {
            guard let mine = shares.first(where: { $0.key == me }), mine.amount > 0, !back.contains(me) else { return nil }
            (name, friend) = who(by, shares.first { $0.key == by }?.part)
            guard !name.isEmpty else { return nil }
            youOwe = true; people = 1; amount = money(mine.amount); self.key = by
        }
    }
}
