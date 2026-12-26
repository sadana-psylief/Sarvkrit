import AppKit
import SwiftUI

final class DockPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func accessibilityRole() -> NSAccessibility.Role? { .toolbar }
}

/// Owns the bar. Modelled on `ShelfController`: it stays up when it loses key focus, joins every
/// Space, and does not dismiss itself because the pointer wandered off.
@MainActor
final class DockController: NSObject {
    static let shared = DockController()

    private(set) var panel: DockPanel?
    private var library: NSPanel?
    private var feature: DockFeature?
    private var isNotchOn: () -> Bool = { false }
    private var landing: DispatchWorkItem?
    private var isLine = false

    func configure(feature: DockFeature, isNotchOn: @escaping () -> Bool) {
        self.feature = feature
        self.isNotchOn = isNotchOn
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.applyFrame(animated: false) } }
        feature.relayout = { [weak self] in self?.applyFrame(animated: true) }
        feature.showDock = { [weak self] in self?.show() }
        feature.hideDock = { [weak self] in self?.hide() }
        feature.dockIsVisible = { [weak self] in self?.panel?.isVisible == true }
    }

    func show() {
        guard let feature else { return }
        if panel == nil {
            let panel = makePanel()
            panel.host(DockView(feature: feature, store: feature.store))
            self.panel = panel
        }
        applyFrame(animated: false)
        panel?.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
        hideLibrary()
    }

    func showLibrary() {
        guard let feature else { return }
        if library == nil {
            let library = makeLibrary()
            library.host(DockLibraryView(feature: feature) { [weak self] in self?.library?.close() })
            library.delegate = self
            self.library = library
        }
        if let panel, let library, let screen = panel.screen ?? NSScreen.main {
            library.setFrameOrigin(DockLayout.libraryOrigin(
                size: library.frame.size, bar: panel.frame, edge: feature.store.document.activeProfile.edge,
                visibleFrame: screen.visibleFrame))
        }
        library?.orderFrontRegardless()
    }

    func hideLibrary() { library?.close() }

    private func applyFrame(animated: Bool) {
        guard let feature, let panel else { return }
        let profile = feature.store.document.activeProfile
        guard let screen = screen(for: profile) ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let full = DockLayout.fittedSize(profile: profile, visibleFrame: visible)
        let collapsed = feature.isCollapsed && profile.autoHide
        let size = collapsed ? DockLayout.lineSize(bar: full, edge: profile.edge) : full
        let origin = DockLayout.origin(edge: profile.edge, barSize: size, visibleFrame: visible,
                                       notchRoom: isNotchOn() && screen.safeAreaInsets.top > 0 ? NotchLedge.oneRow : 0)
        let frame = CGRect(origin: origin, size: size)
        landing?.cancel()
        let wasLine = isLine
        isLine = collapsed
        if collapsed != wasLine, animated {
            // The bar moves inside the window, which has to be big enough for it the whole way.
            guard collapsed else { return panel.setFrame(frame, display: true) }
            let landing = DispatchWorkItem { [weak panel] in panel?.setFrame(frame, display: true) }
            self.landing = landing
            DispatchQueue.main.asyncAfter(deadline: .now() + Theme.Motion.windowShrinkDelay, execute: landing)
        } else if animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let duration = Theme.Motion.panelResizeDuration
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                panel.animator().setFrame(frame, display: true)
            }
            // Window animations stop while the display sleeps. The bar must not wake up on the wrong side.
            let landing = DispatchWorkItem { [weak panel] in
                if let panel, panel.frame != frame { panel.setFrame(frame, display: true) }
            }
            self.landing = landing
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.1, execute: landing)
        } else {
            panel.setFrame(frame, display: true)
        }
        panel.level = profile.aboveWindows ? .floating : .normal
    }

    private func screen(for profile: DockProfile) -> NSScreen? {
        switch profile.display {
        case .menuBar:
            return NSScreen.screens.first ?? NSScreen.main
        case .pointer:
            return NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        case .named:
            guard let id = profile.namedDisplayID.flatMap(UInt32.init) else { return NSScreen.main }
            return NSScreen.screens.first { screen in
                DockScreens.id(of: screen) == id
            } ?? NSScreen.main
        }
    }

    private func makePanel() -> DockPanel {
        let panel = DockPanel(
            contentRect: .zero,
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        // Dark whatever the Mac is set to, like the other tools over the desktop. On the window, so that
        // its popovers and native controls are too.
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }

    private func makeLibrary() -> NSPanel {
        let panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: DockMetrics.library),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Add to the Dock"
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }
}

extension DockController: NSWindowDelegate {
    /// However it was closed. Left in edit mode, a bar that hides itself would stop doing so.
    func windowWillClose(_ notification: Notification) { feature?.endEditing() }
}

enum DockScreens {
    static func id(of screen: NSScreen) -> UInt32? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
    }

    static func labeled() -> [(id: String, name: String)] {
        NSScreen.screens.compactMap { screen in
            guard let id = id(of: screen) else { return nil }
            return (String(id), screen.localizedName)
        }
    }
}
