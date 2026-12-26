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

    struct Events {
        var hover: (Bool) -> Void = { _ in }
        var dragOver: (Bool) -> Void = { _ in }
        /// False when there was nothing in it the shelf can hold.
        var drop: (NSPasteboard) -> Bool = { _ in false }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(geometry: NotchGeometry, events: Events) {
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

        let content = NotchContentView(events: events)
        let host = NSHostingView(rootView: NotchView(model: model))
        host.sizingOptions = []
        host.frame = content.bounds
        host.autoresizingMask = [.width, .height]
        content.addSubview(host)
        contentView = content
    }

    func show(_ presentation: NotchPriority.Presentation, overFullScreen: Bool, respondsToHover: Bool,
              acceptsDrops: Bool = false) {
        var behaviour: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if overFullScreen { behaviour.insert(.fullScreenAuxiliary) }
        if collectionBehavior != behaviour { collectionBehavior = behaviour }
        // A window that ignores the mouse is not told about drags either.
        ignoresMouseEvents = !(acceptsDrops || (presentation.ledge?.takesClicks ?? respondsToHover))

        let width = geometry.cutout.width
        let ledgeHeight = presentation.ledge.map { NotchLedge.height(of: $0, width: width) } ?? 0
        resize(toFit: ledgeHeight)
        if !isVisible { orderFrontRegardless() }
        guard model.presentation != presentation else { return }
        model.show(presentation, ledgeHeight: ledgeHeight)
    }

    func close(animated: Bool) {
        guard animated, model.presentation != .nothing else { return orderOut(nil) }
        model.show(.nothing, ledgeHeight: 0)
        ignoresMouseEvents = true
        // Held by the closure until it is back in the notch and gone.
        DispatchQueue.main.asyncAfter(deadline: .now() + Theme.Motion.windowShrinkDelay + Theme.Motion.rimVanishDuration) {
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
        DispatchQueue.main.asyncAfter(deadline: .now() + Theme.Motion.windowShrinkDelay, execute: work)
    }
}

/// Reports the pointer arriving and leaving without the app being active, which SwiftUI's `onHover`
/// does not promise for a window that can never be key. Also catches what is dropped on it.
final class NotchContentView: NSView {
    private let events: NotchPanel.Events

    init(events: NotchPanel.Events) {
        self.events = events
        super.init(frame: .zero)
        // The same types as the shelf's edge strips. `ShelfDropReader` decides what is usable.
        registerForDraggedTypes([.fileURL, .URL, .string, .rtf, .png, .tiff])
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func mouseEntered(with event: NSEvent) { events.hover(true) }
    override func mouseExited(with event: NSEvent) { events.hover(false) }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        events.dragOver(true)
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func draggingExited(_ sender: NSDraggingInfo?) { events.dragOver(false) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        events.drop(sender.draggingPasteboard)
    }

    /// The first click has to count: this window can never be made key by an earlier one.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
