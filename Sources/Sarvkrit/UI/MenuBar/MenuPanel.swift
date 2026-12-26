import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The window under the menu bar icon.
///
/// Takes the keyboard without making Sarvkrit the active app, so whatever the user was working in
/// stays in front.
final class MenuPanel: NSPanel {
    var onCancel: () -> Void = {}

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
                   backing: .buffered, defer: true)
        isFloatingPanel = true
        // Over a full-screen app as well. After `isFloatingPanel`, which resets the level.
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        setAccessibilityTitle("Sarvkrit")
    }

    override func cancelOperation(_ sender: Any?) { onCancel() }

    /// Escape gets here as a plain key when nothing inside has the focus.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) { onCancel() } else { super.keyDown(with: event) }
    }

    /// Puts fresh content in and returns how tall it wants to be.
    ///
    /// The hosting view sits inside a plain one. As the window's own content view it would resize the
    /// window itself, and fight the animation in `MenuBarController`.
    func setContent(_ content: some View, width: CGFloat) -> CGFloat {
        let host = NSHostingView(rootView: content)
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 1))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        contentView = container
        return host.fittingSize.height
    }

    /// Lets go of the content, and with it every timer and reading that only ran to be looked at.
    func removeContent() { contentView = NSView() }
}

/// Keeps the content at its own height against the top edge while the window grows or shrinks
/// around it, and says when that height changes.
struct MenuPanelFrame<Content: View>: View {
    let onHeight: (CGFloat) -> Void
    @ViewBuilder var content: Content

    private static var outline: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.sheet, style: .continuous)
    }

    var body: some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self, of: \.size.height, action: onHeight)
            // Never taller than the window, which is still catching up when a page is taller than the last.
            // With no minimum this would be as tall as the page, and its corners cut off.
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .background(Theme.Palette.paper)
            .clipShape(Self.outline)
            .overlay(Self.outline.strokeBorder(Theme.Palette.hairline))
    }
}
