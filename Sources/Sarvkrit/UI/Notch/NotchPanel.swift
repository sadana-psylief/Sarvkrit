import AppKit
import SwiftUI

/// The window around one display's notch.
///
/// Always exactly as big as what is drawn. A larger window with an empty part would take the clicks
/// meant for whatever is underneath.
final class NotchPanel: NSPanel {
    private let geometry: NotchGeometry
    private let model: NotchViewModel
    private var shrink: DispatchWorkItem?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(geometry: NotchGeometry, onHover: @escaping (Bool) -> Void) {
        self.geometry = geometry
        self.model = NotchViewModel(geometry: geometry)
        super.init(contentRect: geometry.panelFrame(ledgeHeight: 0),
                   styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        isFloatingPanel = true
        // Above the menu bar, or the line would be drawn behind it. After `isFloatingPanel`, which
        // resets the level.
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        // The ledge is part of the notch, and the notch is black in both appearances.
        appearance = NSAppearance(named: .darkAqua)

        let content = HoverView(onHover: onHover)
        let host = NSHostingView(rootView: NotchView(model: model))
        host.sizingOptions = []
        host.frame = content.bounds
        host.autoresizingMask = [.width, .height]
        content.addSubview(host)
        contentView = content
    }

    func show(_ presentation: NotchPriority.Presentation, overFullScreen: Bool, respondsToHover: Bool) {
        var behaviour: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if overFullScreen { behaviour.insert(.fullScreenAuxiliary) }
        if collectionBehavior != behaviour { collectionBehavior = behaviour }
        ignoresMouseEvents = !(presentation.ledge?.takesClicks ?? respondsToHover)

        let ledgeHeight = presentation.ledge.map { NotchLedge.height(of: $0, width: geometry.cutout.width) } ?? 0
        resize(toFit: ledgeHeight)
        if !isVisible { orderFrontRegardless() }
        guard model.presentation != presentation else { return }
        model.show(presentation, ledgeHeight: ledgeHeight)
    }

    func close(animated: Bool) {
        guard animated, model.presentation != .nothing else { return orderOut(nil) }
        model.show(.nothing, ledgeHeight: 0)
        ignoresMouseEvents = true
        // Held by the closure until the line has faded.
        DispatchQueue.main.asyncAfter(deadline: .now() + Theme.Motion.rimCloseDuration) {
            self.orderOut(nil)
        }
    }

    /// Grows at once and shrinks afterwards, so the window is never smaller than the shape inside it
    /// while that is still moving.
    private func resize(toFit ledgeHeight: CGFloat) {
        shrink?.cancel()
        shrink = nil
        let target = geometry.panelFrame(ledgeHeight: ledgeHeight)
        guard frame != target else { return }
        guard target.height < frame.height else { return setFrame(target, display: true) }
        let work = DispatchWorkItem { [weak self] in self?.setFrame(target, display: true) }
        shrink = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Theme.Motion.rimCloseDuration, execute: work)
    }
}

/// Reports the pointer arriving and leaving without the app being active, which SwiftUI's `onHover`
/// does not promise for a window that can never be key.
private final class HoverView: NSView {
    private let onHover: (Bool) -> Void

    init(onHover: @escaping (Bool) -> Void) {
        self.onHover = onHover
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }
    /// The first click has to count: this window can never be made key by an earlier one.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
