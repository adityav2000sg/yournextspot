import SwiftUI
import UIKit

/// iPad (1.3.3): the few pieces that let phone screens sit well on a big screen. On iPhone every one of these is a no-op,
/// so nothing there moves.
enum Pad {
    /// An iPad, in any window size (Split View and Slide Over included).
    static let isPad = UIDevice.current.userInterfaceIdiom == .pad
    /// How wide a column of content gets on a wide iPad window: past this, rows and cards read like a stretched phone.
    static let column: CGFloat = 700
}

private struct ReadableColumn: ViewModifier {
    @Environment(\.horizontalSizeClass) private var size
    var width: CGFloat
    func body(content: Content) -> some View {
        if Pad.isPad && size == .regular {
            content.frame(maxWidth: width, alignment: .leading).frame(maxWidth: .infinity)
        } else {
            // A page is as wide as the phone whatever is on it: with only a few short words left, a scroll view shrinks to
            // their width and takes the page's colour with it.
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A sheet on iPad: a centred form (or page) instead of the system's default size. iPhone keeps its own sheets.
private struct PadSheet: ViewModifier {
    var page: Bool
    func body(content: Content) -> some View {
        if Pad.isPad {
            if page { content.presentationSizing(.page) } else { content.presentationSizing(.form) }
        } else {
            content
        }
    }
}

/// The main tabs on iPad: a sidebar on a wide window, the usual tab bar when the window is narrow.
private struct PadSidebar: ViewModifier {
    func body(content: Content) -> some View {
        if Pad.isPad {
            content.tabViewStyle(.sidebarAdaptable).defaultAdaptableTabBarPlacement(.automatic)
        } else {
            content
        }
    }
}

extension View {
    /// The root TabView: a sidebar on a regular-width iPad window, the tab bar everywhere else. iPhone is untouched.
    func padSidebar() -> some View { modifier(PadSidebar()) }

    /// Content in one centred column, at most about 700 pt wide, on a regular-width iPad window. Put it on what sits
    /// inside a screen's ScrollView, so the scroll view (and its background) still fills the window and scrolls from anywhere.
    func readableColumn(_ width: CGFloat = Pad.column) -> some View { modifier(ReadableColumn(width: width)) }

    /// On iPad, size this sheet as a form (small, centred) or a page (bigger, for lists and pickers).
    func padSheet(page: Bool = false) -> some View { modifier(PadSheet(page: page)) }
}

/// What an empty search field says. In a longer language, on a small phone or in large text the whole hint doesn't always
/// fit, and a field cuts it short with dots: then it says "Search" instead. Use it on a TextField with no title.
private struct FieldHint: ViewModifier {
    let hint: LocalizedStringKey
    let empty: Bool
    let short: LocalizedStringKey
    func body(content: Content) -> some View {
        content
            .accessibilityLabel(Text(hint))
            .background(alignment: .leading) {
                if empty {
                    ViewThatFits(in: .horizontal) {
                        Text(hint)
                        Text(short)
                    }
                    .lineLimit(1).foregroundStyle(Ember.ink2)
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
}

extension View {
    /// `short` is what it says when the hint doesn't fit.
    func hint(_ hint: LocalizedStringKey, empty: Bool, short: LocalizedStringKey = "Search") -> some View { modifier(FieldHint(hint: hint, empty: empty, short: short)) }
}

extension UIViewController {
    /// A share sheet (or anything shown as a popover on iPad) needs somewhere to point, or iPad stops the app. With no
    /// button to point at, it sits in the middle of the screen with no arrow. Does nothing on iPhone.
    func anchorPopover(in view: UIView, at rect: CGRect? = nil) {
        guard let pop = popoverPresentationController else { return }
        pop.sourceView = view
        if let rect {
            pop.sourceRect = rect
        } else {
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
    }
}
