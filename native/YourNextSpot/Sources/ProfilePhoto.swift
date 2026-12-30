import SwiftUI
import PhotosUI

/// Profile photos: yours and your friends', kept in memory and on disk by user and version.
@MainActor
final class AvatarStore: ObservableObject {
    static let shared = AvatarStore()
    @Published private(set) var images: [String: UIImage] = [:]
    private var loading: Set<String> = []
    private let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("avatars", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private func key(_ id: String, _ v: Int64) -> String { "\(id)-\(v)" }

    func image(for id: String, version: Int64?) -> UIImage? {
        guard let version else { return nil }
        return images[key(id, version)]
    }

    func put(_ jpeg: Data, for id: String, version: Int64?) {
        guard let version, let img = UIImage(data: jpeg) else { return }
        let k = key(id, version)
        images[k] = img
        try? jpeg.write(to: dir.appendingPathComponent(k + ".jpg"))
    }

    func load(_ id: String, version: Int64?) async {
        guard let version, !AppConfig.demo else { return }
        let k = key(id, version)
        guard images[k] == nil, !loading.contains(k) else { return }
        if let d = try? Data(contentsOf: dir.appendingPathComponent(k + ".jpg")), let img = UIImage(data: d) { images[k] = img; return }
        loading.insert(k); defer { loading.remove(k) }
        if let d = try? await API.data("/avatar/\(id)") { put(d, for: id, version: version) }
    }

    /// Centre-crops to a square and shrinks to 400 px, so it stays small (about 30 KB).
    nonisolated static func squareJPEG(_ image: UIImage, side: CGFloat = 400) -> Data? {
        let s = min(image.size.width, image.size.height)
        guard s > 0 else { return nil }
        let scale = side / s
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        let out = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { _ in
            image.draw(in: CGRect(x: (side - image.size.width * scale) / 2, y: (side - image.size.height * scale) / 2,
                                  width: image.size.width * scale, height: image.size.height * scale))
        }
        return out.jpegData(compressionQuality: 0.8)
    }
}

/// Your own photo (or initial) with a camera badge; tap to choose or remove.
struct ProfilePhotoButton: View {
    @EnvironmentObject var session: Session
    @ObservedObject private var avatars = AvatarStore.shared
    @State private var pick: PhotosPickerItem?
    @State private var showPicker = false
    @State private var working = false
    var size: CGFloat = 72

    private var initial: String { String((session.user?.displayName ?? "").prefix(1)).uppercased() }
    private var photo: UIImage? {
        guard let u = session.user else { return nil }
        return avatars.image(for: u.id, version: u.avatarVersion)
    }

    var body: some View {
        Menu {
            MenuItems {
                Button(photo == nil ? "Add a photo" : "Change photo", systemImage: "photo") { showPicker = true }
                if session.user?.avatarVersion != nil {
                    Button("Remove photo", systemImage: "trash", role: .destructive) { Task { working = true; await session.setAvatar(nil); working = false } }.tint(.red)
                }
            }
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFill()
                    } else if session.user == nil {
                        Image(systemName: "person.fill").scaledFont(size * 0.42, .semibold, cap: 1).foregroundStyle(Ember.ink2)
                            .frame(width: size, height: size).background(Ember.ink.opacity(0.08))
                    } else {
                        Monogram(initial: initial, hue: Monogram.hue(for: session.user?.id ?? ""), size: size)
                    }
                }
                .frame(width: size, height: size).clipShape(Circle())
                .overlay { if working { ProgressView().tint(.white).frame(width: size, height: size).background(.black.opacity(0.35), in: Circle()) } }
                // Only once there's an account to put a photo on.
                if session.user != nil {
                    Image(systemName: "camera.fill").scaledFont(11, .semibold, cap: 1.35)
                        .foregroundStyle(Theme.onPrimary)
                        .frame(width: 26, height: 26).emberFill(Circle(), glow: false)
                        .overlay(Circle().stroke(Theme.card, lineWidth: 2))
                }
            }
        }
        .disabled(session.user == nil || working)
        .photosPicker(isPresented: $showPicker, selection: $pick, matching: .images)
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                working = true
                if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) { await session.setAvatar(img) }
                working = false; pick = nil
            }
        }
        .task(id: session.user?.avatarVersion) {
            if let u = session.user { await avatars.load(u.id, version: u.avatarVersion) }
        }
        .accessibilityLabel("Profile photo")
    }
}
