import Intents
import SwiftUI

// MARK: - Friends' faces in the iPhone's own share row

/// After you've sent somebody a place, iOS may put their face in the row at the top of the share sheet, in any app. Tapping
/// it opens Chili's share card with them already chosen. iOS decides who shows and learns only on the phone; it's told who,
/// never what was said.
@MainActor
enum ShareRowFaces {
    #if APPCLIP
    static func offer(_ f: Friend) {}
    static func forget(_ id: String) {}
    static func forgetAll() {}
    #else
    static func offer(_ f: Friend) {
        guard !AppConfig.demo else { return }
        let intent = INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText, content: nil,
                                         speakableGroupName: INSpeakableString(spokenPhrase: f.name), conversationIdentifier: f.id,
                                         serviceName: nil, sender: nil, attachments: nil)
        if let face = AvatarStore.shared.image(for: f.id, version: f.avatarVersion) ?? letter(f), let png = face.pngData() {
            intent.setImage(INImage(imageData: png), forParameterNamed: \.speakableGroupName)
        }
        let i = INInteraction(intent: intent, response: nil)
        i.direction = .outgoing
        i.groupIdentifier = f.id
        i.donate(completion: nil)
    }
    /// Blocked or removed: iOS stops suggesting them.
    static func forget(_ id: String) { INInteraction.delete(with: id, completion: nil) }
    /// Sign-out: the next person here isn't offered the last one's friends.
    static func forgetAll() { INInteraction.deleteAll(completion: nil) }

    /// Their initial on their colour, for a friend with no photo.
    private static func letter(_ f: Friend) -> UIImage? {
        let r = ImageRenderer(content: Monogram(initial: f.initials, hue: f.hue, size: 120))
        r.scale = 2
        return r.uiImage
    }
    #endif
}
