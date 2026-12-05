import SwiftUI
import MapKit
import Charts

struct PassportView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(title: "Passport", subtitle: "Your 2026") {
                    ShareLink(item: "My 2026 on YourNextSpot: 47 spots, 63 visits. https://yournextspot.netlify.app") {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .medium))
                            .frame(width: 36, height: 36)
                            .background(Theme.card, in: Circle())
                    }
                }

                PassportCover()

                mapCard

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    Stamp(icon: "fork.knife", label: "Favourite cuisine", value: "Italian", note: "14 visits", tint: Theme.secondary)
                    Stamp(icon: "arrow.counterclockwise", label: "Most returned to", value: "Atlas", note: "Coffeehouse · 6×")
                    Stamp(icon: "moon.stars", label: "Favourite meal", value: "Dinner", note: "52% of visits", tint: Theme.tertiary)
                    Stamp(icon: "cloud.rain", label: "Toughest month", value: "July", note: "Averaged 6.4")
                }

                Card(padding: 18) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Visits by month").font(.subheadline.weight(.medium))
                            Spacer()
                            Text("Busiest: November").font(.caption).foregroundStyle(.secondary)
                        }
                        Chart(Array(Sample.months.enumerated()), id: \.offset) { i, m in
                            BarMark(x: .value("Month", "\(i)"), y: .value("Visits", m.1), width: .ratio(0.55))
                                .clipShape(Capsule())
                                .foregroundStyle(i == 10 ? Theme.secondary : Theme.primary.opacity(0.35))
                        }
                        .chartXAxis {
                            AxisMarks { v in
                                AxisValueLabel {
                                    if let s = v.as(String.self), let i = Int(s) { Text(Sample.months[i].0) }
                                }
                            }
                        }
                        .chartYAxis(.hidden)
                        .frame(height: 130)
                    }
                }

                Card(padding: 18) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Top cuisines").font(.subheadline.weight(.medium))
                        ForEach(Array(Sample.cuisines.enumerated()), id: \.offset) { i, c in
                            HStack(spacing: 12) {
                                Text("\(i + 1)").font(Theme.figure(15)).foregroundStyle(.secondary).frame(width: 16)
                                Text(c.0).font(.subheadline)
                                    .frame(width: 92, alignment: .leading)
                                GeometryReader { g in
                                    Capsule().fill(i == 0 ? Theme.primary : Theme.primary.opacity(0.3))
                                        .frame(width: g.size.width * CGFloat(c.1) / 14)
                                }
                                .frame(height: 8)
                                Text("\(c.1)").font(Theme.figure(15)).frame(width: 24, alignment: .trailing)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
        }
        .background(Theme.ground)
    }

    private var mapCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Map(initialPosition: .region(MKCoordinateRegion(
                center: .init(latitude: 1.305, longitude: 103.83),
                span: .init(latitudeDelta: 0.13, longitudeDelta: 0.13)))) {
                ForEach(Sample.dots) { d in
                    Annotation(d.name, coordinate: d.coordinate, anchor: .center) {
                        Circle().fill(Theme.secondary).frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 2))
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .frame(height: 210)
            .allowsHitTesting(false)

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your Singapore").font(.subheadline.weight(.medium))
                    Text("11 of 55 neighbourhoods · next up: Joo Chiat").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("20%").font(Theme.figure(26))
            }
            .padding(16)
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// The passport itself: the one object in the app with its own colour.
struct PassportCover: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.ink)
            // Fine guilloche-style rings, like security print on a real passport.
            Canvas { ctx, size in
                let c = CGPoint(x: size.width * 0.92, y: size.height * 0.1)
                for r in stride(from: 30.0, through: 420.0, by: 9.0) {
                    let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                    ctx.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.06)), lineWidth: 0.7)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("YOURNEXTSPOT · PASSPORT").font(.caption2.weight(.semibold)).kerning(1.6)
                    Spacer()
                    Text("SG · 2026").font(.caption2.weight(.semibold)).kerning(1.6)
                }
                .foregroundStyle(.white.opacity(0.6))

                Spacer(minLength: 18)

                Text("47").font(.system(size: 76, weight: .semibold)).monospacedDigit().kerning(-2)
                    .foregroundStyle(Color(hex: 0xF0B94A))
                Text("spots this year").font(.subheadline).foregroundStyle(.white.opacity(0.7))

                Spacer(minLength: 20)

                HStack(spacing: 0) {
                    CoverStat(value: "63", label: "Visits")
                    CoverStat(value: "31", label: "New spots")
                    CoverStat(value: "118h", label: "At the table")
                    CoverStat(value: "7.9", label: "Avg score")
                }
            }
            .padding(20)
        }
        .frame(height: 270)
        .shadow(color: Theme.ink.opacity(0.25), radius: 16, y: 8)
    }
}

struct CoverStat: View {
    let value: String, label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Theme.figure(20)).foregroundStyle(.white)
            Text(label).font(.caption2).foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Stamp: View {
    let icon: String, label: String, value: String, note: String
    var tint: Color = Theme.primary
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.system(size: 22, weight: .semibold)).kerning(-0.3).lineLimit(1).minimumScaleFactor(0.7)
                Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
