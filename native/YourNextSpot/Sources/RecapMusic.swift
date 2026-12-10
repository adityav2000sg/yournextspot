import AVFoundation
import SwiftUI

/// Music for the year's recap. Ambient (follows the silent switch, mixes with anything already playing), fades in
/// over 0.8 s when the recap opens and out when it closes, loops without a gap, and never plays in the background.
/// Quietly does nothing until a track named "recap" (m4a, mp3 or caf) is in the app.
@MainActor
final class RecapMusic: ObservableObject {
    static let shared = RecapMusic()
    @AppStorage("recap.muted") var muted = false { willSet { objectWillChange.send() } }
    private var player: AVAudioPlayer?
    private var fading: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    static var available: Bool { url != nil }
    private static var url: URL? {
        ["m4a", "mp3", "caf"].lazy.compactMap { Bundle.main.url(forResource: "recap", withExtension: $0) }.first
    }

    func start() {
        guard let url = Self.url else { return }
        if player == nil {
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            player = try? AVAudioPlayer(contentsOf: url)
            player?.numberOfLoops = -1
            player?.prepareToPlay()
        }
        let nc = NotificationCenter.default
        if observers.isEmpty {
            observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in RecapMusic.shared.player?.pause() }
            })
            observers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in RecapMusic.shared.resume() }
            })
        }
        resume()
    }

    private func resume() {
        guard let player, !muted else { return }
        player.volume = 0
        player.play()
        fade(to: 0.6, over: 0.8)
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        fade(to: 0, over: 0.6) { [weak self] in
            self?.player?.stop(); self?.player = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func toggleMute() {
        muted.toggle()
        if muted { fade(to: 0, over: 0.3) { [weak self] in self?.player?.pause() } } else { resume() }
    }

    private func fade(to target: Float, over seconds: Double, then done: (() -> Void)? = nil) {
        fading?.cancel()
        guard let player else { done?(); return }
        player.setVolume(target, fadeDuration: seconds)
        fading = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, self != nil else { return }
            done?()
        }
    }
}
