import SwiftUI

// The title steps of docs/ember/SYSTEM.md, spelled as the design polish branch (project-thread-u9t9wi) spells them, so our
// screens are written once. DELETE THIS FILE when that branch is merged in: Theme.swift and Monogram.swift bring the real ones,
// each with its own cut of Bricolage.
struct TypoStep: Hashable {
    let size: CGFloat, tracking: CGFloat
    static let poster = TypoStep(size: 76, tracking: -1.4), hero = TypoStep(size: 56, tracking: -0.9), large = TypoStep(size: 40, tracking: -0.5)
    static let title = TypoStep(size: 30, tracking: -0.2), section = TypoStep(size: 24, tracking: 0), group = TypoStep(size: 20, tracking: 0)
    var font: Font { Typo.display(size) }
}
extension Text { func typo(_ s: TypoStep) -> Text { font(s.font).tracking(s.tracking) } }
extension View { func typo(_ s: TypoStep) -> some View { font(s.font).tracking(s.tracking) } }
extension FullName {
    init(_ name: String, step: TypoStep? = nil, weight: Font.Weight = .semibold) {
        self.init(name, size: step?.size ?? 17, weight: weight, display: step != nil)
    }
}
