import SwiftUI

/// Home: one quiet row for bookings your calendar remembers, with their photos stacked, instead of a list of them.
struct CalendarHomeRow: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var watch = CalendarWatch.shared

    var body: some View {
        if let first = watch.unlogged.first {
            let n = watch.unlogged.count
            let recent = Date.now.timeIntervalSince(first.date) < 6 * 86400
            let day = recent ? first.date.formatted(.dateTime.weekday(.wide)) : first.date.formatted(.dateTime.day().month(.abbreviated))
            let more = watch.unlogged.dropFirst().prefix(2).map(\.place.name)
            // The list opens from the app's root, not from this row: logging the last booking takes this row away,
            // and a sheet hung on it went too, taking the log screen and its "Logged" moment with it.
            VStack(spacing: 10) {
                Button { AppRouter.shared.openCalendar = true } label: {
                    HStack(spacing: 12) {
                        PlaceThumb(place: first.place, size: CGSize(width: 120, height: 120), corner: 14)
                            .frame(width: 52, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Label("From your calendar", systemImage: "calendar")
                                .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ember.kicker).labelStyle(TightLabel())
                            Text("\(first.place.name), \(day)").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(1)
                            Text("How was it?").font(.system(size: 13.5)).foregroundStyle(Ember.ink2)
                        }
                        Spacer(minLength: 4)
                        Text("Rate").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 16).frame(minHeight: 36).emberFill(Capsule())
                    }
                    .padding(12)
                    .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .buttonStyle(.pressable)
                // More waiting: two ghost layers peek out underneath, like a stack of notifications.
                .background(alignment: .bottom) {
                    if n > 1 {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Ember.c(0x161010))
                                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Ember.line, lineWidth: 1))
                                .padding(.horizontal, 28).offset(y: n > 2 ? 16 : 8).opacity(n > 2 ? 1 : 0)
                            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Ember.c(0x1E1614))
                                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Ember.line, lineWidth: 1))
                                .padding(.horizontal, 14).offset(y: 8)
                        }
                        .accessibilityHidden(true)
                    }
                }
                .padding(.bottom, n > 1 ? (n > 2 ? 16 : 8) : 0)
                if n > 1 {
                    Text("\(n - 1) more: " + ListFormatter.localizedString(byJoining: more + (n > 3 ? ["\(n - 3) others"] : [])))
                        .font(.system(size: 13.5)).foregroundStyle(Ember.ink3).lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(n) calendar \(n == 1 ? "booking" : "bookings") to log. \(first.place.name), \(day). How was it?")
            .accessibilityAddTraits(.isButton)
        }
    }
}

/// The bookings to log, a card each, grouped by month, newest first.
struct CalendarInboxView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var watch = CalendarWatch.shared
    @State private var logging: CalendarWatch.Booking?
    @State private var showAll = false

    private struct Month: Identifiable { let id: Date; let title: String; let bookings: [CalendarWatch.Booking] }

    private var months: [Month] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: watch.unlogged) { cal.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
        let thisYear = cal.component(.year, from: .now)
        return groups.keys.sorted(by: >).map { start in
            let title = cal.component(.year, from: start) == thisYear
                ? start.formatted(.dateTime.month(.wide))
                : start.formatted(.dateTime.month(.wide).year())
            return Month(id: start, title: title, bookings: groups[start, default: []].sorted { $0.date > $1.date })
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12, pinnedViews: .sectionHeaders) {
                    if watch.unlogged.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").scaledFont(34, cap: 1.35).foregroundStyle(Theme.primaryText)
                            Text(watch.scanning ? "Looking through your calendar…" : "All caught up").font(Typo.headline)
                        }
                        .frame(maxWidth: .infinity).padding(.top, 80)
                    }
                    ForEach(months) { m in
                        Section {
                            ForEach(m.bookings) { b in
                                BookingCard(booking: b, log: { logging = b },
                                            hide: { withAnimation(.snappy) { watch.hide(b) } })
                                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            }
                        } header: {
                            HStack {
                                Text(m.title).font(Typo.headline)
                                Spacer()
                                Text("\(m.bookings.count)").font(Typo.secondary).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 8)
                            .background(Theme.ground)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("From your calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { showAll = true } label: { Image(systemName: "magnifyingglass") }
                        .accessibilityLabel("Search, logged and hidden bookings")
                }
            }
            .appDestinations()
            .task { await watch.scan(store: store) }
            // Back from checking a place: whatever you open next isn't that booking any more.
            .onAppear { watch.checking = nil }
            // Logged from the place page instead of Log it: move those bookings along too.
            .onChange(of: store.visits.count) { _, _ in watch.sweep(store: store) }
            .sheet(item: $logging) { b in
                LogVisitView(place: b.place, date: b.date).onDisappear { watch.finished(b, store: store) }
            }
            .sheet(isPresented: $showAll) { CalendarFindsView() }
        }
        .plainPushes()
        .sessionErrors()
    }
}

private struct BookingCard: View {
    let booking: CalendarWatch.Booking
    var log: () -> Void
    var hide: () -> Void

    private var when: String {
        let d = booking.date
        let sameYear = Calendar.current.isDate(d, equalTo: .now, toGranularity: .year)
        let day = sameYear ? d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                           : d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        let h = c.hour ?? 0
        // Midnight on the dot is an all-day event: no meal to name.
        if h == 0 && (c.minute ?? 0) == 0 { return day }
        let meal = h < 11 ? "Breakfast" : h < 15 ? "Lunch" : h < 17 ? "Afternoon" : h < 22 ? "Dinner" : "Late"
        return "\(day) · \(meal)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Tap the photo or name to check it's the right place before logging.
            ZoomLink(value: Route.place(booking.place)) {
                VStack(alignment: .leading, spacing: 0) {
                    PlaceThumb(place: booking.place, size: CGSize(width: 720, height: 300), corner: 0)
                        .frame(maxWidth: .infinity).frame(height: 130).clipped()
                        .overlay(alignment: .topTrailing) { CheckPlaceTag().padding(10) }
                    HStack(spacing: 6) {
                        Text(booking.place.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1)
                        Image(systemName: "chevron.right").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(.tertiary)
                    }
                    .padding([.horizontal, .top], 14)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Logging from that place page then uses this booking's date, not today's.
            .simultaneousGesture(TapGesture().onEnded { CalendarWatch.shared.checking = booking })
            .accessibilityHint("Opens the place page")
            VStack(alignment: .leading, spacing: 4) {
                Text(when).font(Typo.secondary).foregroundStyle(.secondary)
                if let t = booking.title?.trimmingCharacters(in: .whitespaces), !t.isEmpty, t.lowercased() != booking.place.name.lowercased() {
                    Label(t, systemImage: "calendar").font(Typo.caption).foregroundStyle(.tertiary).lineLimit(1)
                }
                HStack(spacing: 10) {
                    Button(action: log) {
                        Text("Log it").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.onPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44).emberFill(Capsule())
                    }
                    Button(action: hide) {
                        Text("Not a visit").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 44).background(Theme.ink.opacity(0.08), in: Capsule())
                    }
                }
                .buttonStyle(.pressable)
                .padding(.top, 8)
            }
            .padding(.horizontal, 14).padding(.bottom, 14).padding(.top, 4)
        }
        .background(Ember.ink.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

/// "Check" on a photo: tap through to the place page to see it's the right spot.
struct CheckPlaceTag: View {
    var body: some View {
        Label("Check", systemImage: "magnifyingglass").scaledFont(12, .semibold)
            .foregroundStyle(.white).padding(.horizontal, 10).frame(height: 28)
            .background(.black.opacity(0.55), in: Capsule())
    }
}
