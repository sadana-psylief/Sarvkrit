import CoreGraphics
import Foundation

/// Sizes and times that belong to the Dock bar alone. How it looks comes from `Theme`.
enum DockMetrics {
    static let padding: CGFloat = 10
    static let gap: CGFloat = 12
    /// From the edge of the usable screen.
    static let inset: CGFloat = 8
    /// Hidden, the bar is a line. The window round it is thicker, or there would be nothing to point at.
    static let lineThickness: CGFloat = 4
    static let lineWindow: CGFloat = 12
    static let revealDelay: TimeInterval = 0.15
    static let hideDelay: TimeInterval = 0.4
    static let platePadding: CGFloat = 8
    static let separatorBreadth: CGFloat = 1
    static let separatorMargin: CGFloat = 4
    static let minHit: CGFloat = 28
    static let hoverScale: CGFloat = 1.04
    static let pressScale: CGFloat = 0.97
    static let lift: CGFloat = 2
    static let namesExtra: CGFloat = 16
    static let library = CGSize(width: 560, height: 440)
    static let librarySidebar: CGFloat = 150
    static let artwork: CGFloat = 36
    static let gauge = CGSize(width: 40, height: 26)
    static let runningDot: CGFloat = 4

    static let plateCompact: CGFloat = 120
    static let plateRegular: CGFloat = 168
    static let plateWide: CGFloat = 240
    static let searchWidth: CGFloat = 200

    /// How often anything is asked over the network. The Mac's own readings are free, and are read on
    /// every tick instead.
    static let refreshInterval: TimeInterval = 5 * 60
    static let staleAfter: TimeInterval = 10 * 60
    static let mailInterval: TimeInterval = 2 * 60
}
