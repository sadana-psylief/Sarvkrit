import SwiftUI

/// Numbers that belong to the dock bar and nowhere else.
///
/// `Theme` stays the settings language. The bar is a different surface — always dark, sitting on
/// the desktop — and sharing those tokens would pull a settings row toward a pill, or a pill
/// toward a form.
enum DockTheme {
    static let padding: CGFloat = 10
    static let gap: CGFloat = 8
    static let inset: CGFloat = 8
    static let fade: CGFloat = 16
    static let stripThickness: CGFloat = 4
    static let revealDelay: TimeInterval = 0.15
    static let hideDelay: TimeInterval = 0.4
    static let roundedCorner: CGFloat = 22
    static let plateCorner: CGFloat = 16
    static let plateCornerCompact: CGFloat = 12
    static let platePaddingH: CGFloat = 10
    static let platePaddingV: CGFloat = 8
    static let separatorBreadth: CGFloat = 1
    static let separatorMargin: CGFloat = 4
    static let removeBadge: CGFloat = 14
    static let minHit: CGFloat = 28
    static let hoverScale: CGFloat = 1.04
    static let pressScale: CGFloat = 0.97
    static let lift: CGFloat = 2
    static let namesExtra: CGFloat = 16
    static let libraryWidth: CGFloat = 560
    static let libraryHeight: CGFloat = 440
    static let librarySidebar: CGFloat = 168
    static let artwork: CGFloat = 36
    static let ring: CGFloat = 28
    static let ringStroke: CGFloat = 2.5
    static let phaseBar: CGFloat = 4
    static let runningDot: CGFloat = 4

    static let plateCompact: CGFloat = 120
    static let plateRegular: CGFloat = 168
    static let plateWide: CGFloat = 240
    static let searchWidth: CGFloat = 200

    static let hero: CGFloat = 20
    static let title: CGFloat = 13
    static let caption: CGFloat = 11
    static let eyebrow: CGFloat = 10

    static let stroke = Color.white.opacity(0.12)
    static let strokeContrast = Color.white.opacity(0.28)
    static let strokeOpaque = Color.white.opacity(0.20)
    static let plate = Color.white.opacity(0.08)
    static let plateHover = Color.white.opacity(0.14)
    static let plateContrast = Color.white.opacity(0.14)
    static let captionColor = Color.white.opacity(0.64)
    static let captionContrast = Color.white.opacity(0.80)
    static let eyebrowColor = Color.white.opacity(0.48)
    static let separator = Color.white.opacity(0.10)
    static let shadow = Color.black.opacity(0.35)
    static let opaqueBar = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)

    static let refreshInterval: TimeInterval = 5 * 60
    static let staleAfter: TimeInterval = 10 * 60
    static let mailInterval: TimeInterval = 2 * 60
    static let clockInterval: TimeInterval = 1
    static let idleThreshold: TimeInterval = 60
}
