import SwiftUI

struct SpotsView: View {
    @State private var showAdd = Launch.has("-search")
    @State private var path: [Visit] = Launch.has("-detail") ? [Sample.visits[0]] : []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    ScreenHeader(title: "Spots", subtitle: "Saturday 5 December") {
                        Button { showAdd = true } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 17, weight: .regular))
                                .frame(width: 36, height: 36)
                                .overlay(Circle().strokeBorder(Theme.hairline))
                        }
                        .accessibilityLabel("Add a spot")
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Summary(value: "47", label: "spots")
                        Summary(value: "63", label: "visits")
                        Summary(value: "20%", label: "of Singapore")
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        Eyebrow(text: "Recent").padding(.bottom, 6)
                        ForEach(Sample.visits) { v in
                            NavigationLink(value: v) { VisitRow(visit: v) }
                                .buttonStyle(.plain)
                            Hairline()
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .background(Theme.ground)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Visit.self) { SpotDetailView(visit: $0) }
            .sheet(isPresented: $showAdd) { AddSpotView() }
        }
    }
}

struct Summary: View {
    let value: String, label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Theme.figure(34))
            Text(label).font(.footnote).foregroundStyle(.secondary)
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
                Text(visit.spot).font(.body)
                Text("\(visit.cuisine) · \(visit.area)").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                ScoreText(score: visit.score)
                Text(visit.date).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}
