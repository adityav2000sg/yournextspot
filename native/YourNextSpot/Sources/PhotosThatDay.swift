#if !APPCLIP
import SwiftUI
import Photos
import CoreLocation

// MARK: - Your own photos from the day a find is about
//
// "Were you there on 12 March?" is easier to answer with what you photographed that evening in front of you. Asked for with a button,
// never on its own. Read on this phone, shown, and let go: nothing is copied, sent or attached to the visit.
// A photo is never proof: it says when it was taken, and that it was near the place only when its own location says so.
// One taken somewhere else that evening isn't shown.

struct DayPhoto: Identifiable {
    let id: String
    let image: UIImage
    let taken: Date
    let near: Bool
}

enum DayPhotos {
    /// From an hour before the booking to four after it.
    static let before: TimeInterval = 3600, after: TimeInterval = 4 * 3600
    static let close: CLLocationDistance = 250

    /// Nil: taken somewhere else. True: near the place. False: the photo doesn't say where.
    static func near(_ photo: CLLocation?, _ place: CLLocation) -> Bool? {
        guard let photo, photo.horizontalAccuracy >= 0 else { return false }
        return photo.distance(from: place) <= close ? true : nil
    }

    static func find(_ place: Place, at start: Date) async -> [DayPhoto] {
        let spot = CLLocation(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude)
        let picked: [(PHAsset, Bool)] = await Task.detached(priority: .userInitiated) {
            let o = PHFetchOptions()
            o.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@", start.addingTimeInterval(-before) as NSDate, start.addingTimeInterval(after) as NSDate)
            o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
            o.fetchLimit = 200
            var all: [(PHAsset, Bool)] = []
            PHAsset.fetchAssets(with: .image, options: o).enumerateObjects { a, _, _ in
                if a.mediaSubtypes.contains(.photoScreenshot) { return }
                if let n = near(a.location, spot) { all.append((a, n)) }
            }
            return Array((all.filter(\.1) + all.filter { !$0.1 }).prefix(3))
        }.value
        var out: [DayPhoto] = []
        for (a, n) in picked {
            guard let d = a.creationDate, let i = await image(a) else { continue }
            out.append(DayPhoto(id: a.localIdentifier, image: i, taken: d, near: n))
        }
        return out
    }

    private static func image(_ a: PHAsset) async -> UIImage? {
        await withCheckedContinuation { c in
            let o = PHImageRequestOptions()
            o.deliveryMode = .highQualityFormat   // one answer, not a blurred one first
            o.isNetworkAccessAllowed = true       // kept in iCloud, not on the phone
            o.resizeMode = .fast
            PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: 480, height: 480), contentMode: .aspectFill, options: o) { i, _ in c.resume(returning: i) }
        }
    }
}

/// Under the entry on a find's page. Nothing at all when there's no photo, or Chili may not look.
struct PhotosThatDay: View {
    let booking: CalendarWatch.Booking
    @State private var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @State private var photos: [DayPhoto]?
    @State private var asked = false
    private var may: Bool { access == .authorized || access == .limited }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let photos, !photos.isEmpty {
                HStack(spacing: 8) {
                    ForEach(photos) { p in
                        Image(uiImage: p.image).resizable().scaledToFill()
                            .frame(width: 96, height: 96).clipShape(Corner.shape(Corner.small))
                            .accessibilityLabel("Your photo, taken at \(time(p.taken))")
                    }
                }
                Text(line(photos)).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            } else if asked, photos != nil {
                Text("Chili found no photos from there that day.").font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            } else if access == .notDetermined {
                Button("See your photos from that day") {
                    Task { access = await PHPhotoLibrary.requestAuthorization(for: .readWrite); asked = true }
                }
                .buttonStyle(.textLink)
                .accessibilityHint("They're only read on this phone")
            }
        }
        .task(id: "\(booking.id)|\(access.rawValue)") {
            photos = nil
            guard may else { return }
            let found = await DayPhotos.find(booking.place, at: booking.date)
            guard !Task.isCancelled else { return }
            withAnimation(Weight.fade) { photos = found }
        }
    }

    /// The time where it was taken, as the calendar entry is shown.
    private func time(_ d: Date) -> String { EventWords.asWritten(d, zone: booking.zone).formatted(date: .omitted, time: .shortened) }
    private func line(_ p: [DayPhoto]) -> String {
        guard let first = p.first else { return "" }
        return first.near ? String(localized: "From your photos, taken near here at \(time(first.taken))") : String(localized: "From your photos, taken that day at \(time(first.taken))")
    }
}
#endif
