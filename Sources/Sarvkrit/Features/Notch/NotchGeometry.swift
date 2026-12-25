import CoreGraphics

/// Where the notch is on a display, and the window needed to draw around it.
///
/// Screen coordinates, so y grows upwards and the top of a display is its `maxY`.
struct NotchGeometry: Equatable {
    /// The camera housing. On a display without one, a line of no height under the menu bar, which
    /// lets both kinds of display share one shape: a notch of depth zero is a straight line.
    let cutout: CGRect
    let hasNotch: Bool

    /// The width used where there is no notch to measure. Close to a real one, so what is inside is
    /// laid out the same way on both.
    static let standInWidth: CGFloat = 184
    static let lineWidth: CGFloat = 2.5
    /// Room for the line outside the cutout.
    static let margin: CGFloat = 4

    init(frame: CGRect, safeAreaTop: CGFloat, left: CGRect?, right: CGRect?, menuBarHeight: CGFloat) {
        if safeAreaTop > 0, let left, let right, right.minX > left.maxX {
            hasNotch = true
            cutout = CGRect(x: left.maxX, y: frame.maxY - safeAreaTop,
                            width: right.minX - left.maxX, height: safeAreaTop)
        } else {
            hasNotch = false
            cutout = CGRect(x: (frame.midX - Self.standInWidth / 2).rounded(),
                            y: frame.maxY - max(0, menuBarHeight),
                            width: Self.standInWidth, height: 0)
        }
    }

    /// The window for a ledge of this height. It only ever grows downwards: the space beside the
    /// notch belongs to the menu bar, and there is no quick way to ask what is in it.
    func panelFrame(ledgeHeight: CGFloat) -> CGRect {
        let bottom = cutout.minY - max(0, ledgeHeight) - Self.margin
        let frame = CGRect(x: cutout.minX - Self.margin, y: bottom,
                           width: cutout.width + Self.margin * 2, height: cutout.maxY - bottom)
        // A notch can start on a half point and a window can't. Rounded outwards on both sides, so
        // the cutout stays in the middle; left alone, macOS rounds one side and the line is off.
        return frame.integral
    }

    /// Length of the line at rest: down one side, along the bottom and up the other.
    var lineLength: CGFloat { cutout.width + cutout.height * 2 }
}
