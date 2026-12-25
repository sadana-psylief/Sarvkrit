import AppKit
import SwiftUI

/// The look of everything that floats over a capture.
///
/// **Deliberately dark in both appearances, unlike the rest of the app.** Sarvkrit's settings
/// follow the system theme because they sit among other windows; capture chrome sits on top of
/// *the user's screen*, which is arbitrary content. A surface that turned white in light mode
/// would fight whatever is behind it and read as part of the page being captured rather than as a
/// tool over it. Every screen-capture tool worth copying makes the same choice.
///
/// These are the only numbers the capture UI is allowed to invent, the same rule `Theme` sets for
/// the settings surfaces.
enum CaptureChrome {

    enum Metrics {
        /// Radius of the floating bars. Measured at 0.26 × height — noticeably **not** a capsule,
        /// which is the first thing that goes wrong when you eyeball this shape.
        static let barRadius: CGFloat = 16
        static let barPadding: CGFloat = 6
        /// Gap between two adjacent bars, e.g. the mode bar and the size bar.
        static let barGap: CGFloat = 16

        /// One mode cell: icon over label. Measured 67 × 50 with a 10pt gap; taken slightly
        /// larger here because our longest label ("Fullscreen") needs the room.
        static let cellWidth: CGFloat = 72
        static let cellHeight: CGFloat = 54
        static let cellGap: CGFloat = 10
        static let cellRadius: CGFloat = 10

        static let iconSize: CGFloat = 20
        static let dividerHeight: CGFloat = 40
        static let fieldRadius: CGFloat = 6

        /// The post-capture thumbnail.
        static let thumbnailWidth: CGFloat = 220
        static let thumbnailRadius: CGFloat = 12
        /// Inset from the screen corner it is anchored to.
        static let thumbnailInset: CGFloat = 20
        static let thumbnailGap: CGFloat = 10
    }

    enum Colours {
        /// The app's own dark paper, considerably more opaque than a translucent panel looks like it
        /// should be. At 55% the bar washed out over bright content and the labels stopped being
        /// readable.
        static let surface = Theme.Tone(light: 0x1D1916, dark: 0x1D1916).color.opacity(0.92)
        /// A light hairline just inside, and a dark one just outside. The outer ring is what
        /// separates the bar from a light wallpaper; without it the shape dissolves.
        static let borderInner = Color.white.opacity(0.08)
        static let borderOuter = Color.black.opacity(0.7)

        /// Hover and selection share a fill. What marks the selection is its icon turning marigold.
        static let cellHover = Color.white.opacity(0.05)
        static let cellSelected = Color.white.opacity(0.05)

        static let label = Color.white.opacity(0.8)
        static let labelStrong = Color.white
        static let icon = Color.white
        static let iconSelected = Theme.Palette.live
        static let divider = Color.white.opacity(0.05)
        /// An inset field, e.g. a dimension box.
        static let field = Color(red: 0.118, green: 0.118, blue: 0.122)

        /// Everything outside the selection while choosing an area.
        static let selectionDim = Color.black.opacity(0.5)
    }

    /// Colours for the things drawn straight onto the frozen screen.
    ///
    /// Separate from `Colours` because these are `NSColor` — the selection overlay draws into a
    /// `CGContext`, not SwiftUI — and because they answer a question the panel colours never face:
    /// **the backdrop is the user's own screen and can be any colour at all.** Every one of these
    /// is therefore a *pair*, a light core with a dark edge, which is the only thing that stays
    /// legible on both a black terminal and a white page. A single tone always loses somewhere;
    /// grey loses on grey.
    enum Overlay {
        /// The bright part of a guide line or a marker.
        static let guideCore = NSColor(white: 1, alpha: 0.95)
        /// The darker line just outside it, so the core survives pale content.
        ///
        /// Moderate on purpose. Heavier reads as a drop shadow rather than an instrument, and it
        /// would swamp the dim the selection already lays down.
        static let guideEdge = NSColor(white: 0, alpha: 0.45)
        /// Width of the core stroke, and of the edge that carries it.
        static let guideWidth: CGFloat = 1
        static let guideEdgeWidth: CGFloat = 3
    }

    enum Text {
        static let label = Font.system(size: Theme.Typography.title, weight: .regular)
        static let value = Font.system(size: Theme.Typography.title, weight: .regular).monospacedDigit()
        static let caption = Font.system(size: Theme.Typography.body, weight: .regular)
    }

    /// The shared background for a floating bar: a real blur, a dark wash over it, and a hairline.
    struct Bar<Content: View>: View {
        var radius: CGFloat = Metrics.barRadius
        /// Off in a window that has a shadow of its own.
        var castsShadow = true
        @ViewBuilder var content: Content

        var body: some View {
            content
                // Dark whatever the Mac is set to, and so is everything in it.
                .environment(\.colorScheme, .dark)
                .tint(Theme.Palette.live)
                // Order matters: the dark wash sits *over* the blur, not under it. The other way
                // round the blur tints everything behind, which on bright content leaves the bar
                // washed out and unreadable.
                .background(Colours.surface)
                .background(VisualEffectBackground())
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .inset(by: 0.5)
                        .strokeBorder(Colours.borderInner, lineWidth: 1)
                )
                // The dark ring sits *outside* the shape. On a pale wallpaper the light hairline
                // alone disappears and the bar loses its edge entirely.
                .overlay(
                    RoundedRectangle(cornerRadius: radius + 1, style: .continuous)
                        .inset(by: -1)
                        .strokeBorder(Colours.borderOuter, lineWidth: 1)
                )
                .shadow(color: .black.opacity(castsShadow ? 0.25 : 0), radius: 8, y: 2)
        }
    }
}

/// An `NSVisualEffectView` behind SwiftUI content.
///
/// SwiftUI's `.regularMaterial` adapts to the system appearance; this stays dark on purpose, for
/// the reason `CaptureChrome` records.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .vibrantDark)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}
