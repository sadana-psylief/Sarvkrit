import AppKit
import Combine
import SwiftUI

/// The menu bar icon and the panel it opens.
///
/// SwiftUI's `MenuBarExtra` did both until the panel needed to change height smoothly. It sizes and
/// places its own window, so every correction from outside was a second writer fighting the first.
@MainActor
final class MenuBarController: NSObject, NSWindowDelegate {
    static let shared = MenuBarController()

    private(set) var item: NSStatusItem?
    private(set) var panel: MenuPanel?
    private var app: AppState?
    private var content: () -> AnyView = { AnyView(EmptyView()) }
    private var icon: () -> (state: MenuBarIconState, text: String?) = { (.idle, nil) }
    private var shown: (state: MenuBarIconState, text: String?)?
    private var subscriptions: Set<AnyCancellable> = []
    private var visibility: AnyCancellable?
    private var clickMonitor: Any?
    /// Where the icon was when the panel opened. Text beside the icon comes and goes, and the panel
    /// must not follow it sideways while somebody is using it.
    private var anchor: (icon: CGRect, visible: CGRect)?
    private var landing: DispatchWorkItem?

    var isOpen: Bool { panel?.isVisible == true }

    /// - Parameter content: Built afresh each time the panel opens.
    func start(app: AppState, content: @escaping () -> AnyView) {
        self.app = app
        self.content = content
        let features = app.features
        guard let keepAwake = features.compactMap({ $0 as? KeepAwakeFeature }).first,
              let micMute = features.compactMap({ $0 as? MuteMicrophoneFeature }).first,
              let privacy = features.compactMap({ $0 as? PrivacyGuardFeature }).first,
              let monitor = features.compactMap({ $0 as? SystemMonitorFeature }).first,
              let water = features.compactMap({ $0 as? WaterReminderFeature }).first else { return }

        icon = {
            (MenuBarIconState.current(
                keepAwakeRunning: keepAwake.isRunning, systemSleepDisabled: keepAwake.systemSleepDisabled,
                microphoneMuted: micMute.isMuted || privacy.isMicrophoneMuted,
                cameraOn: privacy.isCameraOn, thirst: water.thirst),
             MenuBarIconState.trailingText(
                countdown: MenuBarIconState.countdownText(remaining: keepAwake.remainingTime),
                liveData: monitor.menuBarLine))
        }
        // Twice a minute is enough for a countdown in minutes. Anything else publishes when it changes.
        let countdown = Timer.publish(every: 30, tolerance: 5, on: .main, in: .common).autoconnect()
            .filter { _ in keepAwake.remainingTime != nil }.map { _ in () }
        // Each announces a change before making it, so the values are read on the next turn.
        Publishers.MergeMany([keepAwake.objectWillChange, micMute.objectWillChange, privacy.objectWillChange,
                              monitor.objectWillChange, water.objectWillChange])
            .merge(with: countdown).receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.updateIcon() }.store(in: &subscriptions)

        setIcon(visible: app.showMenuBarIcon)
        app.objectWillChange.receive(on: DispatchQueue.main).map { app.showMenuBarIcon }.removeDuplicates()
            .sink { [weak self] in self?.setIcon(visible: $0) }.store(in: &subscriptions)
    }

    // MARK: The icon

    private func setIcon(visible: Bool) {
        guard visible != (item != nil) else { return }
        guard visible else {
            close()
            visibility = nil
            item.map(NSStatusBar.system.removeStatusItem)
            item = nil
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        // ⌘-dragging it off the bar is the same as switching it off in Settings.
        item.behavior = .removalAllowed
        item.isVisible = true
        visibility = item.publisher(for: \.isVisible).dropFirst().filter { !$0 }
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.app?.showMenuBarIcon = false }

        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(toggle)
        // On the press, like every other menu.
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        button.imagePosition = .imageLeading
        // Fixed-width digits, or every reading would shove the icons beside this one along.
        button.font = .monospacedDigitSystemFont(ofSize: Theme.Typography.caption, weight: .medium)
        shown = nil
        updateIcon()
    }

    private func updateIcon() {
        guard let button = item?.button else { return }
        let new = icon()
        if let shown, shown == new { return }
        shown = new
        // Symbols are templates, so this follows a light or dark menu bar. Never a coloured one.
        button.image = NSImage(systemSymbolName: new.state.symbolName, accessibilityDescription: nil)
        button.title = new.text ?? ""
        button.setAccessibilityLabel(
            [new.state.accessibilityLabel, new.text].compactMap { $0 }.joined(separator: ", "))
    }

    // MARK: The panel

    @objc func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        guard let button = item?.button, let window = button.window, let screen = window.screen ?? .main
        else { return }
        let panel = self.panel ?? MenuPanel()
        self.panel = panel
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }

        let anchor = (icon: window.convertToScreen(button.convert(button.bounds, to: nil)),
                      visible: screen.visibleFrame)
        self.anchor = anchor
        let height = panel.setContent(
            MenuPanelFrame(onHeight: { [weak self] in self?.resize(to: $0) }) { content() },
            width: Theme.Size.dropdownWidth)
        panel.setFrame(frame(height: height, anchor: anchor), display: true)
        panel.makeKeyAndOrderFront(nil)
        // After the press that opened it, whose end would switch the highlight off again.
        DispatchQueue.main.async { [weak self] in
            if self?.isOpen == true { button.highlight(true) }
        }
        // Clicking another menu bar icon or the desktop does not always take the keyboard away.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in self?.closeUnlessOnIcon()
        }
    }

    func close() {
        guard isOpen else { return }
        clickMonitor.map(NSEvent.removeMonitor)
        clickMonitor = nil
        landing?.cancel()
        anchor = nil
        item?.button?.highlight(false)
        panel?.orderOut(nil)
        panel?.removeContent()
    }

    func windowDidResignKey(_ notification: Notification) { closeUnlessOnIcon() }

    /// A press on the icon closes the panel by itself. Closing it here first would make that same press
    /// open it again.
    private func closeUnlessOnIcon() {
        if NSEvent.pressedMouseButtons != 0, let anchor, anchor.icon.contains(NSEvent.mouseLocation) { return }
        close()
    }

    private func resize(to height: CGFloat) {
        guard isOpen, let panel, let anchor else { return }
        landing?.cancel()
        let target = frame(height: height, anchor: anchor)
        guard abs(target.height - panel.frame.height) > 0.5 else { return }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            return panel.setFrame(target, display: true)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Theme.Motion.panelResizeDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(target, display: true)
        }
        // Window animations stop while the display sleeps. It must not wake to a panel of the wrong size.
        let landing = DispatchWorkItem { [weak panel] in
            if let panel, panel.frame != target { panel.setFrame(target, display: true) }
        }
        self.landing = landing
        DispatchQueue.main.asyncAfter(deadline: .now() + Theme.Motion.panelResizeDuration + 0.1, execute: landing)
    }

    private func frame(height: CGFloat, anchor: (icon: CGRect, visible: CGRect)) -> CGRect {
        let limit = MenuPanelPlacement.maxHeight(under: anchor.icon, in: anchor.visible)
        return MenuPanelPlacement.frame(
            under: anchor.icon, size: CGSize(width: Theme.Size.dropdownWidth, height: min(height, limit)),
            in: anchor.visible)
    }
}
