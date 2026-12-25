import CoreGraphics

/// Where the menu panel goes. Pure, because the cases most likely to be wrong are a second display and
/// a short screen, which are the ones nobody has to hand.
enum MenuPanelPlacement {
    /// Between the menu bar and the panel, and between the panel and the edge of the screen.
    static let gap: CGFloat = 6

    /// Where to hang the panel from: the icon, or the top right corner when the icon is nowhere near a
    /// menu bar. macOS can report one it hasn't placed yet at the bottom of the screen, and a panel hung
    /// from there has no height at all.
    static func anchor(icon: CGRect, in visible: CGRect) -> CGRect {
        icon.minY > visible.midY ? icon : CGRect(x: visible.maxX, y: visible.maxY, width: 0, height: 0)
    }

    /// Lined up with the icon's left edge and moved in only as far as the screen needs.
    ///
    /// The top never moves, whatever the height. A panel too tall for the screen runs off the bottom
    /// rather than sliding up over the menu bar; `maxHeight` is there so that doesn't come up.
    static func frame(under icon: CGRect, size: CGSize, in visible: CGRect) -> CGRect {
        let rightmost = visible.maxX - gap - size.width
        let x = max(visible.minX + gap, min(icon.minX, rightmost))
        return CGRect(x: x, y: top(under: icon, in: visible) - size.height,
                      width: size.width, height: size.height)
    }

    static func maxHeight(under icon: CGRect, in visible: CGRect) -> CGFloat {
        top(under: icon, in: visible) - visible.minY - gap
    }

    /// With the menu bar set to hide itself, `visible` reaches the top of the screen and only the icon
    /// says where the bar ends.
    private static func top(under icon: CGRect, in visible: CGRect) -> CGFloat {
        min(icon.minY, visible.maxY) - gap
    }
}
