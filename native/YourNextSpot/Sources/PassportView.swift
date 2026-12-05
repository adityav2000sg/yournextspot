import SwiftUI

struct PassportView: View {
    private let lit: Set<Int> = [3, 4, 14, 15, 16, 25, 26, 27, 30, 37, 41]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                ScreenHeader(title: "Passport", subtitle: "2026") {
                    ShareLink(item: "My 2026 on YourNextSpot") {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 17))
                            .frame(width: 36, height: 36)
                            .overlay(Circle().strokeBorder(Theme.hairline))
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("47").font(Theme.figure(96)).kerning(-2)
                    Text("spots this year, across 63 visits").foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Eyebrow(text: "Singapore covered")
                        Spacer()
                        Text("11 of 55 neighbourhoods").font(.footnote).foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 11), spacing: 5) {
                        ForEach(0..<55, id: \.self) { i in
                            Circle()
                                .fill(lit.contains(i) ? Color.primary : Color(uiColor: .systemFill))
                                .frame(width: 9, height: 9)
                        }
                    }
                    Text("20%").font(Theme.figure(34))
                }

                VStack(spacing: 0) {
                    StatLine(label: "Favourite cuisine", value: "Italian", note: "14 visits, averaging 8.4")
                    StatLine(label: "Most returned to", value: "Atlas Coffeehouse", note: "6 visits")
                    StatLine(label: "Your average", value: "7.9", note: "Toughest month was July")
                    StatLine(label: "Hours at the table", value: "118", note: "Almost five whole days")
                    StatLine(label: "New this year", value: "31", note: "Places you tried for the first time")
                }

                VStack(alignment: .leading, spacing: 12) {
                    Eyebrow(text: "When you eat out")
                    GeometryReader { g in
                        HStack(spacing: 2) {
                            ForEach(Array(meals.enumerated()), id: \.offset) { i, m in
                                Rectangle().fill(Color.primary.opacity(1 - Double(i) * 0.22))
                                    .frame(width: (g.size.width - 6) * m.1)
                            }
                        }
                    }
                    .frame(height: 6)
                    .clipShape(Capsule())
                    HStack {
                        ForEach(meals, id: \.0) { m in
                            VStack(alignment: .leading, spacing: 0) {
                                Text("\(Int(m.1 * 100))%").font(Theme.figure(20))
                                Text(m.0).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
        .background(Theme.ground)
    }

    private var meals: [(String, Double)] {
        [("Dinner", 0.52), ("Lunch", 0.21), ("Drinks", 0.15), ("Breakfast", 0.12)]
    }
}

struct StatLine: View {
    let label: String, value: String, note: String
    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(label).font(.subheadline).foregroundStyle(.secondary)
                    Text(note).font(.caption).foregroundStyle(.tertiary)
                }
                Spacer(minLength: 12)
                Text(value).font(Theme.figure(26)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.vertical, 16)
        }
    }
}
