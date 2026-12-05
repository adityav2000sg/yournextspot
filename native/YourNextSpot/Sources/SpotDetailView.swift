import SwiftUI

/// A spot you have already been to.
struct SpotDetailView: View {
    let visit: Visit
    @State private var checkIn = Launch.has("-checkin")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                TabView {
                    ForEach(0..<max(visit.photos, 1), id: \.self) { i in
                        PhotoTile(shade: Double(i % 4) / 4)
                    }
                }
                .tabViewStyle(.page)
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(visit.spot).font(.system(size: 32, weight: .regular)).kerning(-0.5)
                    Text("\(visit.cuisine) · \(visit.area)").font(.subheadline).foregroundStyle(.secondary)
                }

                HStack(spacing: 0) {
                    Summary(value: "2", label: "visits")
                    Summary(value: "8.8", label: "your average")
                    Summary(value: "Mar", label: "first visit")
                }

                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow(text: "Your visits").padding(.bottom, 6)
                    HistoryRow(date: "3 Dec", title: "Dinner with Priya", detail: "Crab spaghettini · Date night", score: 9.1)
                    Hairline()
                    HistoryRow(date: "14 Mar", title: "Birthday dinner", detail: "Pappardelle · Group", score: 8.5)
                    Hairline()
                }

                Button { checkIn = true } label: {
                    Text("Log a visit").frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .background(Color.primary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: visit.spot) { Image(systemName: "square.and.arrow.up") }
            }
        }
        .sheet(isPresented: $checkIn) { CheckInView(spot: visit.spot) }
    }
}

struct HistoryRow: View {
    let date: String, title: String, detail: String
    let score: Double
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(date).font(.subheadline).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            ScoreText(score: score)
        }
        .padding(.vertical, 14)
    }
}
