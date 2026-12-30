import SwiftUI
import MapKit
import WatchKit

/// One list: this month's count, the meal waiting on a verdict, then your hit list nearby (open now first).
struct WatchHome: View {
    @EnvironmentObject private var link: WatchLink
    @State private var rating: WatchPayload.Pending?

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in List {
                month
                if !link.heard {
                    Text("Open Chili on your iPhone and your spots turn up here.")
                        .font(.footnote).foregroundStyle(WatchEmber.ink2)
                        .listRowBackground(Color.clear)
                } else {
                    rate
                    nearby
                }
            }
            #if DEBUG
            // Screenshots: -rate opens the meal, -nearby scrolls to the hit list.
            .task {
                let args = ProcessInfo.processInfo.arguments
                try? await Task.sleep(for: .seconds(1))
                if args.contains("-rate") { rating = link.pending }
                if args.contains("-nearby") { scroller.scrollTo(link.context.nearby.last!.id, anchor: .bottom) }
            }
            #endif
            }
            .navigationTitle {
                Text("Chili").font(WatchEmber.display(17)).foregroundStyle(WatchEmber.kicker)
            }
            .containerBackground(Color.black, for: .navigation)
            .navigationDestination(item: $rating) { p in RateView(pending: p) }
        }
    }

    private var month: some View {
        let n = link.context.month.now
        return VStack(alignment: .leading, spacing: 0) {
            Text("\(n)").font(WatchEmber.display(40, relativeTo: .largeTitle)).foregroundStyle(WatchEmber.ink)
                .contentTransition(.numericText())
            Text("Spots this month").font(.footnote).foregroundStyle(WatchEmber.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowBackground(Color.clear)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var rate: some View {
        Section {
            if let p = link.pending {
                Button {
                    WatchEmber.tap()
                    rating = p
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("How was it?").font(.footnote.weight(.semibold)).foregroundStyle(WatchEmber.kicker)
                        Text(p.name).font(WatchEmber.display(18)).foregroundStyle(WatchEmber.ink).lineLimit(2)
                        Text("\(p.when) · \(p.kind)").font(.footnote).foregroundStyle(WatchEmber.ink2).lineLimit(1)
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PressRow())
                .listRowBackground(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchEmber.wash))
                .accessibilityHint("Give it a verdict")
            } else {
                Text(link.context.month.now == 0 && link.context.nearby.isEmpty ? "Log a spot on your iPhone and it shows up here." : "Nothing waiting on a verdict. Nicely done.").font(.footnote).foregroundStyle(WatchEmber.ink2)
                    .listRowBackground(Color.clear)
            }
        }
    }

    @ViewBuilder private var nearby: some View {
        Section {
            if link.context.nearby.isEmpty {
                Text("Nothing from your hit list near here yet.").font(.footnote).foregroundStyle(WatchEmber.ink2)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(link.context.nearby) { s in
                    Button { directions(to: s) } label: { NearbyRow(spot: s) }
                        .buttonStyle(PressRow())
                        .listRowBackground(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchEmber.wash))
                        .accessibilityHint("Directions in Maps")
                }
            }
        } header: {
            Text("I want to go, nearby").font(.footnote.weight(.semibold)).foregroundStyle(WatchEmber.kicker).textCase(nil)
        }
    }

    /// Walking directions in Maps on the watch.
    private func directions(to s: WatchPayload.Nearby) {
        WatchEmber.tap()
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lng)))
        item.name = s.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }
}

private struct NearbyRow: View {
    let spot: WatchPayload.Nearby

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(spot.name).font(WatchEmber.display(16)).foregroundStyle(WatchEmber.ink).lineLimit(2)
            Text([spot.kind, distance].compactMap { $0 }.joined(separator: " · "))
                .font(.footnote).foregroundStyle(WatchEmber.ink2).lineLimit(1)
            if let status {
                Text(status.text).font(.footnote.weight(.semibold)).foregroundStyle(status.color).lineLimit(1)
            }
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var distance: String? {
        guard let m = spot.metres else { return nil }
        return Measurement(value: m, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
    }

    private var status: (text: String, color: Color)? {
        if spot.open == true { return (String(localized: "Open now"), WatchEmber.open) }
        if let at = spot.opensAt { return (at, WatchEmber.ink2) }
        if spot.open == false { return (String(localized: "Shut for today"), WatchEmber.ink2) }
        return nil
    }
}

/// The five verdicts, best first, each in its own colour. One tap saves it.
struct RateView: View {
    let pending: WatchPayload.Pending
    @EnvironmentObject private var link: WatchLink
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Verdict?
    @State private var outcome: WatchLink.Outcome?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(pending.name).font(WatchEmber.display(18)).foregroundStyle(WatchEmber.ink).lineLimit(2)
                Text(pending.when).font(.footnote).foregroundStyle(WatchEmber.ink2)
                if let outcome, let picked {
                    done(outcome, picked).transition(.opacity)
                } else {
                    ForEach(Verdict.best) { v in
                        Button { save(v) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: v.symbol).font(.body.weight(.semibold)).frame(width: 22)
                                Text(v.short).font(.headline)
                                Spacer(minLength: 0)
                                if picked == v { ProgressView().frame(width: 20, height: 20) }
                            }
                            .foregroundStyle(v.on)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(v.color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .opacity(picked == nil || picked == v ? 1 : 0.4)
                        }
                        .buttonStyle(PressRow())
                        .disabled(picked != nil)
                        .accessibilityLabel(v.word)
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle {
            Text("How was it?").foregroundStyle(WatchEmber.kicker)
        }
        .containerBackground(Color.black, for: .navigation)
    }

    private func done(_ o: WatchLink.Outcome, _ v: Verdict) -> some View {
        let line: String = switch o {
        case .phone, .server: String(localized: "On your map. Add photos and dishes on your iPhone.")
        case .queued: String(localized: "Saved. It goes on your map when your iPhone's back in reach.")
        case .gone: String(localized: "Already sorted on your iPhone.")
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: v.symbol).font(.body.weight(.semibold)).foregroundStyle(v.on)
                    .frame(width: 30, height: 30).background(v.color, in: Circle())
                Text(v.word).font(WatchEmber.display(18)).foregroundStyle(WatchEmber.ink)
            }
            Text(line).font(.footnote).foregroundStyle(WatchEmber.ink2)
            Button {
                WatchEmber.tap()
                dismiss()
            } label: {
                Text("Done").font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(WatchEmber.fill, in: Capsule())
            }
            .buttonStyle(PressRow())
            .padding(.top, 4)
        }
    }

    private func save(_ v: Verdict) {
        guard picked == nil else { return }
        WatchEmber.tap()
        picked = v
        Task {
            let o = await link.rate(pending, verdict: v.rawValue)
            WKInterfaceDevice.current().play(o == .gone ? .failure : .success)
            withAnimation(.easeInOut(duration: 0.25)) { outcome = o }
        }
    }
}
