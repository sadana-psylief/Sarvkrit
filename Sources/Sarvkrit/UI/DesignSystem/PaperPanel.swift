import AppKit
import SwiftUI

extension View {
    /// A small window for reading: solid paper, a hairline and round corners.
    ///
    /// Not the dark surface of `CaptureChrome`, which is for tools lying on whatever is on the screen.
    func paperPanel(isHighlighted: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
        return foregroundStyle(Theme.Palette.ink)
            .tint(Theme.Palette.live)
            .background(Theme.Palette.paper)
            .clipShape(shape)
            .overlay(shape.strokeBorder(isHighlighted ? Theme.Palette.live : Theme.Palette.hairline,
                                        lineWidth: isHighlighted ? 2 : 1))
    }
}

extension NSWindow {
    /// Shows a SwiftUI view, and says how big it would like to be.
    ///
    /// **In a plain view, not as the window's content itself.** There, `NSHostingView` resizes the window
    /// on its own whenever it lays out (`updateAnimatedWindowSize`), and it took 19pt off the recording
    /// controls just after they appeared, leaving the timer as "02…". `sizingOptions` does not turn that
    /// off.
    @discardableResult
    func host(_ view: some View) -> CGSize {
        let host = NSHostingView(rootView: view)
        let container = NSView(frame: CGRect(origin: .zero, size: frame.size))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        contentView = container
        return host.fittingSize
    }
}
