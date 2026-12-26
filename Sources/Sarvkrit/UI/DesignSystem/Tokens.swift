import AppKit
import SwiftUI

/// The only numbers any view is allowed to invent.
///
/// The design rule for Sarvkrit is: never hand-roll a control AppKit already provides. Stock
/// `Toggle`, `Slider`, `Form` and `NavigationSplitView` are what make dark mode and VoiceOver work
/// without a line of extra code. What is ours to draw is what AppKit has no version of: the line,
/// as a meter or around the notch, and the paper it sits on.
///
/// `DesignTokenUsageTests` holds the line: a view that writes a font size or corner radius as a
/// number fails it. The few that still do are counted there, and that count may only go down.
enum Theme {
    enum Space {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24

        static let dropdownInset: CGFloat = 12
        static let windowInset: CGFloat = 20
    }

    enum Radius {
        /// Matches the rounding of Tahoe's grouped form cards.
        static let card: CGFloat = 10
        static let module: CGFloat = 10
        /// A window for reading that opens over other apps, such as the clipboard.
        static let panel: CGFloat = 12
        /// Hover and selection fills behind something smaller than a card — a menu row, a tab.
        static let control: CGFloat = 6
        /// Anything fully rounded: status pills, meter bars. Large rather than computed, because
        /// `RoundedRectangle` clamps to half the smaller side and a capsule is what that gives.
        static let pill: CGFloat = 999
        /// A floating window of our own.
        static let sheet: CGFloat = 20
        /// The lower corners of the notch, and of the line around it.
        static let rim: CGFloat = 11
    }

    /// The colours that mean something. Everything else stays with the system's own.
    enum Palette {
        /// Live, or chosen. Never a warning. For lines and fills, not for small text.
        static let live = Tone(light: 0xE58325, dark: 0xF8A347).color
        /// Recording, or a real problem.
        static let alert = Tone(light: 0xD93A2B, dark: 0xFF5A4F).color
        /// The brightness line. Cool, so it is never mistaken for the volume.
        static let daylight = Tone(light: 0x5B7FA6, dark: 0xDCEBFF).color
        static let ink = inkTone.color
        /// Words on top of `live`. White on marigold is too faint to read.
        static let onLive = Tone(light: 0x2A2119, dark: 0x2A2119).color
        static let inkQuiet = inkQuietTone.color
        /// What the menu panel is drawn on. Solid: it is for reading.
        static let paper = paperTone.color
        /// Rules between rows, and the empty part of a meter.
        static let hairline = hairlineTone.color

        static let inkTone = Tone(light: 0x2A2119, dark: 0xF3EBE0)
        static let inkQuietTone = Tone(light: 0x7D6E5E, dark: 0xA89A89,
                                       contrastLight: 0x4A3F34, contrastDark: 0xD8CCBD)
        static let paperTone = Tone(light: 0xFBF7F1, dark: 0x1D1916)
        static let hairlineTone = Tone(light: 0xE6DCCF, dark: 0x3A332C,
                                       contrastLight: 0x8C7E6D, contrastDark: 0x857868)
    }

    /// A colour for each appearance. In code rather than in the asset catalogue, so they sit side by
    /// side and a test can check their contrast.
    struct Tone {
        var light: UInt32
        var dark: UInt32
        /// For Increase Contrast, where the first two would be too faint.
        var contrastLight: UInt32?
        var contrastDark: UInt32?

        func hex(in appearance: NSAppearance.Name?) -> UInt32 {
            switch appearance {
            case .darkAqua: return dark
            case .accessibilityHighContrastAqua: return contrastLight ?? light
            case .accessibilityHighContrastDarkAqua: return contrastDark ?? dark
            default: return light
            }
        }

        var color: Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                let hex = hex(in: appearance.bestMatch(from: [
                    .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]))
                return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
                               green: CGFloat(hex >> 8 & 0xFF) / 255,
                               blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
            })
        }
    }

    /// The type scale.
    ///
    /// These are not new sizes — they are the sizes the app had already settled on across some
    /// fifty call sites, given names so a panel row and a settings row agree by construction
    /// rather than by coincidence. Weights stay at the call site: the same size is regular in a
    /// caption and semibold in a header, and folding that in would need a token per pairing.
    enum Typography {
        /// Small print and the tiny glyphs beside it.
        static let fine: CGFloat = 10
        /// Secondary text under a title, and anything tertiary.
        static let caption: CGFloat = 11
        /// The default for a row's own text.
        static let body: CGFloat = 12
        /// A row title, and the app name in the panel header.
        static let title: CGFloat = 13
        /// A live number sitting beside a meter. Large enough to read at a glance from the menu
        /// bar, small enough that a row stays one line.
        static let metric: CGFloat = 15
        /// The top of a page, and the headline of the menu panel.
        static let stat: CGFloat = 20
    }

    /// The row grid. Alignment in the dropdown is structural, not maintained: every toggle row is
    /// the same height, the icon occupies a fixed leading column, and the switch a fixed trailing
    /// one — so switches line up because they cannot do anything else.
    enum Metrics {
        static let toggleRowHeight: CGFloat = 52
        static let menuRowHeight: CGFloat = 30
        static let iconColumn: CGFloat = 26
        static let switchColumn: CGFloat = 40
        static let rowInset: CGFloat = 12
        /// The recording editor's column of tools.
        static let tabIcon: CGFloat = 15
        static let tabSquare: CGFloat = 34
        static let tabRadius: CGFloat = 8
        /// A row inside a panel card: taller than a menu row because it carries a meter or a
        /// slider, shorter than a toggle row because it has no caption line to reserve.
        static let panelRowHeight: CGFloat = 34
        /// Every meter, straight or around a number. The weight of the line at the notch.
        static let meterHeight: CGFloat = 3
    }

    enum Size {
        /// Wide enough for an app's name, its slider and its output on one row.
        static let dropdownWidth: CGFloat = 380
        /// How tall a page in the menu panel may grow before it scrolls. Features is the one that does.
        static let panelMaxContentHeight: CGFloat = 480
        static let iconTile: CGFloat = 28
        static let windowMin = CGSize(width: 680, height: 440)
        static let windowDefault = CGSize(width: 720, height: 480)
    }

    /// One curve for the whole app. Motion exists to explain what changed — a system utility
    /// that animates for its own sake feels slow.
    enum Motion {
        /// The same curve as a scalar, for the one place motion is not a SwiftUI animation:
        /// `MenuBarController` animates an `NSWindow` frame through `NSAnimationContext`, which takes a
        /// duration and a `CAMediaTimingFunction`. `standard` is derived from it so the
        /// AppKit and SwiftUI halves of "one curve for the whole app" cannot drift apart.
        static let standardDuration: TimeInterval = 0.15

        static let standard: Animation = .easeInOut(duration: standardDuration)

        /// Longer than `standard`, and the one motion in the app that earns it.
        ///
        /// The tray panel's height changes by up to 195pt between panels. At 0.15s that is
        /// ~1200pt/s, which does not read as movement — it reads as a jump that happens to be
        /// blurry, and the handful of frames a display can fit into 150ms at that speed land far
        /// enough apart to look like stepping. Everything else this token family covers moves a
        /// row height or a colour, where 0.15s is right.
        static let panelResizeDuration: TimeInterval = 0.25

        /// The notch opening. A spring, because it starts from wherever a half-finished close left
        /// it, and critically damped, because a bounce on something this small reads as a glitch.
        static let rimOpen: Animation = .spring(response: 0.35, dampingFraction: 1)
        /// Quicker than opening: by now the user has finished with it.
        static let rimCloseDuration: TimeInterval = 0.22
        static let rimClose: Animation = .easeOut(duration: rimCloseDuration)
        /// The black behind the line going, once the notch has closed.
        static let rimVanishDuration: TimeInterval = 0.1
        /// How long after a move began its window may shrink. A move starts a frame or two late, and a
        /// window that shrinks on the dot cuts off the end of it.
        static let windowShrinkDelay: TimeInterval = rimCloseDuration + 0.06
        /// Volume and brightness. A spring keeps its speed when the next press of a held key interrupts
        /// it, where a curve would stop and start.
        static let level: Animation = .spring(response: 0.2, dampingFraction: 1)

        static func rimVanish(reduceMotion: Bool) -> Animation {
            .easeOut(duration: rimVanishDuration).delay(reduceMotion ? 0 : rimCloseDuration)
        }

        /// Pure, so the Reduce Motion contract is unit-testable rather than only observable by eye.
        static func resolved(reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : standard
        }
    }
}

/// Applies `Theme.Motion` while honouring Reduce Motion.
///
/// This has to be a view modifier rather than a static: `\.accessibilityReduceMotion` is an
/// environment value, readable only inside a `View`. The previous version reached for
/// `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` from a computed property, which put
/// an AppKit query inside every row's `body` — and never updated when the setting changed.
private struct StandardMotion<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: V

    func body(content: Content) -> some View {
        content.animation(Theme.Motion.resolved(reduceMotion: reduceMotion), value: value)
    }
}

extension View {
    /// Hand cursor over anything that responds to a click.
    ///
    /// Nothing in this app used to change the cursor at all, so custom `.buttonStyle(.plain)`
    /// controls — menu rows, section headers — gave no sign they were clickable.
    ///
    /// `.pointerStyle` is macOS 15+ and the deployment target is 14.0, hence the gate. The
    /// fallback uses `set()` rather than `push()`/`pop()` deliberately: a missed exit event would
    /// leave an unbalanced cursor stack, and a hand cursor stuck over the whole screen is worse
    /// than never having one.
    @ViewBuilder
    func clickableCursor() -> some View {
        if #available(macOS 15.0, *) {
            pointerStyle(.link)
        } else {
            onHover { inside in
                if inside { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
            }
        }
    }

    /// Animate this view's changes to `value` with the app's one motion token.
    func standardMotion<V: Equatable>(value: V) -> some View {
        modifier(StandardMotion(value: value))
    }
}
