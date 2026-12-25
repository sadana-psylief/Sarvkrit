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

    private var panel: DockPanel?
    private var library: NSPanel?
    private var feature: DockFeature?
    private var collapsed = false

    func configure(feature: DockFeature) {
        self.feature = feature
        feature.relayout = { [weak self] in self?.applyFrame(animated: true) }
        feature.showDock = { [weak self] in self?.show() }
        feature.hideDock = { [weak self] in self?.hide() }
        feature.dockIsVisible = { [weak self] in self?.panel?.isVisible == true }
    }

    func show() {
        guard let feature else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if panel.contentView == nil || !panel.isVisible {
            panel.contentView = NSHostingView(rootView: DockView(feature: feature, store: feature.store))
        }
        applyFrame(animated: false)
        panel.level = feature.store.document.activeProfile.aboveWindows ? .floating : .normal
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
        library?.orderOut(nil)
    }

    func toggleLibrary() {
        guard let feature else { return }
        if library?.isVisible == true {
            library?.orderOut(nil)
            return
        }
        let library = self.library ?? makeLibrary()
        self.library = library
        library.contentView = NSHostingView(rootView: DockLibraryView(feature: feature) {
            library.orderOut(nil)
        })
        library.setContentSize(CGSize(width: DockTheme.libraryWidth, height: DockTheme.libraryHeight))
        if let panel, let screen = panel.screen ?? NSScreen.main {
            var origin = panel.frame.origin
            origin.y = panel.frame.maxY + 8
            if origin.y + DockTheme.libraryHeight > screen.visibleFrame.maxY {
                origin.y = panel.frame.minY - DockTheme.libraryHeight - 8
            }
            library.setFrameOrigin(origin)
        }
        library.orderFrontRegardless()
    }

    private func applyFrame(animated: Bool) {
        guard let feature, let panel else { return }
        let profile = feature.store.document.activeProfile
        let screen = screen(for: profile) ?? NSScreen.main
        guard let screen else { return }
        collapsed = feature.isCollapsed && profile.autoHide
        let full = DockLayout.fittedSize(profile: profile, visibleFrame: screen.visibleFrame)
        let size = collapsed
            ? stripSize(full: full, edge: profile.edge)
            : full
        let origin = DockLayout.origin(edge: profile.edge, barSize: size, visibleFrame: screen.visibleFrame)
        let frame = CGRect(origin: origin, size: size)
        let duration = feature.isCollapsed ? DockTheme.revealDelay : Theme.Motion.panelResizeDuration
        if animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
        panel.level = profile.aboveWindows ? .floating : .normal
    }

    private func stripSize(full: CGSize, edge: DockEdge) -> CGSize {
        if edge.isVertical {
            return CGSize(width: DockTheme.stripThickness, height: full.height)
        }
        return CGSize(width: full.width, height: DockTheme.stripThickness)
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
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }

    private func makeLibrary() -> NSPanel {
        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: DockTheme.libraryWidth, height: DockTheme.libraryHeight),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Widgets"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }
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
