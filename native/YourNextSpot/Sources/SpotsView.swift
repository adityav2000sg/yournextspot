import SwiftUI

struct SpotsView: View {
    @State private var showAdd = Launch.has("-search")
    @State private var path: [Visit] = Launch.has("-detail") ? [Sample.visits[0]] : []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ScreenHeader(title: "Spots", subtitle: "Saturday 5 December") {
                        CircleButton(icon: "plus", label: "Add a spot") { showAdd = true }
                    }

                    Card(padding: 18) {
                        HStack(spacing: 0) {
                            Summary(value: "47", label: "Spots")
                            Divider().frame(height: 36)
                            Summary(value: "63", label: "Visits").padding(.leading, 16)
                            Divider().frame(height: 36)
                            Summary(value: "20%", label: "Of Singapore").padding(.leading, 16)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Eyebrow(text: "Recent").padding(.leading, 4)
                        VStack(spacing: 0) {
                            ForEach(Array(Sample.visits.enumerated()), id: \.element.id) { i, v in
                                NavigationLink(value: v) { VisitRow(visit: v) }
                                    .buttonStyle(.plain)
                                if i < Sample.visits.count - 1 { Divider().padding(.leading, 78) }
                            }
                        }
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .background(Theme.ground)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Visit.self) { v in
                SpotPage(name: v.spot, subtitle: "\(v.cuisine) · \(v.area)", history: v)
            }
            .sheet(isPresented: $showAdd) { AddSpotView() }
        }
    }
}

struct Summary: View {
    let value: String, label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Theme.figure(28))
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct VisitRow: View {
    let visit: Visit
    var body: some View {
        HStack(spacing: 14) {
            PhotoTile(shade: Double(visit.photos % 4) / 4).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(visit.spot).font(.body.weight(.medium))
                Text("\(visit.cuisine) · \(visit.area) · \(visit.date)").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            VStack(spacing: 3) {
                ScoreRing(score: visit.score, size: 38)
                Text(Theme.verdict(visit.score)).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}
