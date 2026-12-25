import AppKit
import Combine
import SwiftUI

/// Runs the notch: gathers what is live, asks `NotchPriority` what to show, and keeps one window per
/// display showing it.
///
/// With nothing live there are no timers, and at most one empty window waiting for the pointer, so an
/// idle notch costs nothing.
@MainActor
final class NotchController {
    static let shared = NotchController()

    /// How long the pointer must rest there first. Long enough that reaching for a menu does not set
    /// it off.
    private static let hoverDelay: TimeInterval = 0.25

    private var notch: NotchFeature?
    private var keepAwake: KeepAwakeFeature?
    private var subscriptions: Set<AnyCancellable> = []

    private var recording: NotchPriority.Recording?
    private var message: NotchPriority.Message?
    private var messageTimeout: DispatchWorkItem?
    /// The display a message opens on. Only one, because the same words arriving on three screens at
    /// once is three interruptions.
    private var messageDisplay: CGDirectDisplayID?
    /// The display the recording was started from, where its controls belong.
    private var recordingDisplay: CGDirectDisplayID?
    private var hoveredDisplay: CGDirectDisplayID?
    private var hoverTimer: DispatchWorkItem?
    private var isDragging = false
    private var dragDisplay: CGDirectDisplayID?
    private var dragEnd: DispatchWorkItem?
    private let warnings = NotchWarningMonitor()
    private var level: NotchPriority.Level?
    private var levelDisplay: CGDirectDisplayID?
    private var levelTimeout: DispatchWorkItem?
    private let systemKeys = SystemKeyHandler()

    /// Set by the app: which of the actions would do something now, and how to do them.
    var availableActions: () -> [NotchAction] = { [] }
    var perform: (NotchAction) -> Void = { _ in }
    /// Puts what was dropped on the shelf.
    var park: (NSPasteboard) -> Bool = { _ in false }

    private var panels: [CGDirectDisplayID: NotchPanel] = [:]

    func start(notch: NotchFeature, keepAwake: KeepAwakeFeature) {
        self.notch = notch
        self.keepAwake = keepAwake
        subscriptions = []
        warnings.onWarning = { [weak self] in
            self?.show(.init(text: $0.text, symbolName: $0.symbolName, isWarning: true))
        }

        // `@Published` announces a change before making it, hence the hop: everything here re-reads
        // the source rather than trusting the value it was handed.
        let main = DispatchQueue.main
        notch.$isActive.removeDuplicates().receive(on: main)
            .sink { [weak self] _ in self?.activeChanged() }.store(in: &subscriptions)
        notch.$opensOnHover.removeDuplicates().dropFirst().receive(on: main)
            .sink { [weak self] _ in self?.refresh() }.store(in: &subscriptions)
        notch.$showsWarnings.removeDuplicates().receive(on: main)
            .sink { [weak self] _ in self?.watchForTrouble() }.store(in: &subscriptions)
        notch.$showsLevels.removeDuplicates().receive(on: main)
            .sink { [weak self] _ in self?.takeOrReturnSystemKeys() }.store(in: &subscriptions)
        AppState.shared.permissions.$isTrusted.removeDuplicates().receive(on: main)
            .sink { [weak self] _ in self?.takeOrReturnSystemKeys() }.store(in: &subscriptions)
        systemKeys.onChange = { [weak self] level, display in
            MainActor.assumeIsolated { self?.show(level, on: display) }
        }
        // Switching a feature on or off changes what pointing at the notch offers.
        AppState.shared.objectWillChange.receive(on: main)
            .map { [weak self] in self?.availableActions() ?? [] }
            .removeDuplicates()
            .sink { [weak self] _ in self?.refresh() }.store(in: &subscriptions)
        keepAwake.$isRunning.removeDuplicates().receive(on: main)
            .sink { [weak self] _ in self?.refresh() }.store(in: &subscriptions)
        keepAwake.$expiresAt.removeDuplicates().receive(on: main)
            .sink { [weak self] _ in self?.refresh() }.store(in: &subscriptions)

        // The model ticks four times a second. Only what changes the picture gets past here.
        let model = RecordingHUDController.shared.model
        model.objectWillChange.receive(on: main)
            .map { [weak model] in model.flatMap(Self.recording(from:)) }
            .removeDuplicates()
            .sink { [weak self] in self?.recordingChanged(to: $0) }.store(in: &subscriptions)

        NotificationCenter.default
            .publisher(for: NSApplication.didChangeScreenParametersNotification).receive(on: main)
            .sink { [weak self] _ in self?.displaysChanged() }.store(in: &subscriptions)
    }

    /// Shows a short message. False when the notch is off, so the caller can show it another way.
    func show(_ text: String, symbolName: String) -> Bool {
        show(NotchPriority.Message(text: text, symbolName: symbolName))
    }

    @discardableResult
    private func show(_ new: NotchPriority.Message) -> Bool {
        guard notch?.isActive == true, let display = Self.displayUnderPointer() else { return false }
        message = new
        messageDisplay = display

        // Re-arm rather than queue, as the toast does: the newest message is the one that matters.
        messageTimeout?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            self?.message = nil
            self?.refresh()
        }
        messageTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + new.duration, execute: timeout)
        refresh()
        return true
    }

    func show(_ new: NotchPriority.Level, on display: CGDirectDisplayID?) {
        guard notch?.isActive == true else { return }
        level = new
        levelDisplay = display ?? Self.displayUnderPointer()
        levelTimeout?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            self?.level = nil
            self?.refresh()
        }
        levelTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + NotchPriority.Level.duration, execute: timeout)
        refresh()
    }

    /// Whether the recording's buttons belong in the notch rather than in the pill.
    ///
    /// Only where there is a real notch. Without one, all that is left at rest is a line a few points
    /// tall, and stopping a recording must never involve a hunt.
    var takesRecording: Bool {
        guard notch?.isActive == true, let display = recordingDisplay ?? Self.displayUnderPointer()
        else { return false }
        return NSScreen.screens.contains { $0.notchDisplayID == display && $0.notchGeometry.hasNotch }
    }

    /// Something the shelf could hold is being dragged, somewhere on the Mac.
    func dragBegan() {
        dragEnd?.cancel()
        dragEnd = nil
        isDragging = true
        refresh()
    }

    /// The mouse button is up. That is heard here before the notch is handed what was dropped, so it
    /// waits: a window that is gone by then would lose it.
    func dragEnded() {
        guard isDragging else { return }
        dragEnd?.cancel()
        let end = DispatchWorkItem { [weak self] in
            self?.isDragging = false
            self?.dragDisplay = nil
            self?.refresh()
        }
        dragEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: end)
    }

    func choose(_ action: NotchAction) {
        // Closed first, so it isn't still sliding away over the thing it opened.
        endHover()
        refresh()
        perform(action)
    }

    func turnOffKeepAwake() {
        guard let keepAwake else { return }
        AppState.shared.setEnabled(keepAwake, false)
    }

    // MARK: What changed

    private static func recording(from model: RecordingHUDModel) -> NotchPriority.Recording? {
        guard model.isRecording else { return nil }
        return NotchPriority.Recording(isPaused: model.isPaused, hasDroppedFrames: model.dropped > 0,
                                       isFresh: model.sinceWake < HUDDimming.wakeSeconds)
    }

    private func recordingChanged(to new: NotchPriority.Recording?) {
        if new == nil {
            recordingDisplay = nil
        } else if recording == nil {
            recordingDisplay = Self.displayUnderPointer()
        }
        recording = new
        refresh()
    }

    private func watchForTrouble() {
        if notch?.isActive == true, notch?.showsWarnings == true { warnings.start() } else { warnings.stop() }
    }

    private func takeOrReturnSystemKeys() {
        if notch?.isActive == true, notch?.showsLevels == true, AppState.shared.permissions.isTrusted {
            systemKeys.start()
        } else {
            systemKeys.stop()
        }
    }

    private func activeChanged() {
        watchForTrouble()
        takeOrReturnSystemKeys()
        RecordingHUDController.shared.placeControls()
        refresh()
    }

    private func displaysChanged() {
        // Rebuilt rather than moved: a display that comes back can have a different notch, scale
        // and menu bar height.
        panels.values.forEach { $0.orderOut(nil) }
        panels = [:]
        endHover()
        // The lid closing on a recording takes its notch away, so the pill has to come back.
        RecordingHUDController.shared.placeControls()
        refresh()
    }

    // MARK: Hover

    private func pointer(isInside: Bool, display: CGDirectDisplayID) {
        if !isInside {
            guard hoveredDisplay == display || hoverTimer != nil else { return }
            endHover()
            refresh()
            return
        }
        guard hoveredDisplay != display else { return }
        hoverTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            self?.hoverTimer = nil
            self?.hoveredDisplay = display
            self?.refresh()
        }
        hoverTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hoverDelay, execute: timer)
    }

    private func endHover() {
        hoverTimer?.cancel()
        hoverTimer = nil
        hoveredDisplay = nil
    }

    // MARK: Drawing

    private func situation(on display: CGDirectDisplayID) -> NotchPriority.Situation {
        var recording = recording
        if display != recordingDisplay { recording?.isFresh = false }
        recording?.hasControls = RecordingHUDController.shared.isShownInNotch
        return NotchPriority.Situation(
            recording: recording, keepAwake: keepAwakeSituation(),
            message: display == messageDisplay ? message : nil,
            level: display == levelDisplay ? level : nil, drag: drag(on: display),
            actions: notch?.opensOnHover == true ? availableActions() : [],
            isHovered: display == hoveredDisplay)
    }

    private func drag(on display: CGDirectDisplayID) -> NotchPriority.Drag? {
        guard isDragging else { return nil }
        return display == dragDisplay ? .overTheNotch : .elsewhere
    }

    private func dragMoved(over isOver: Bool, display: CGDirectDisplayID) {
        if isOver { dragDisplay = display } else if dragDisplay == display { dragDisplay = nil }
        refresh()
    }

    private func keepAwakeSituation() -> NotchPriority.KeepAwake? {
        guard let keepAwake, keepAwake.isRunning else { return nil }
        guard let end = keepAwake.expiresAt, let total = keepAwake.duration.seconds else {
            return NotchPriority.KeepAwake(countdown: nil)
        }
        return NotchPriority.KeepAwake(countdown: .init(endsAt: end, total: total))
    }

    private func refresh() {
        guard notch?.isActive == true else {
            panels.values.forEach { $0.orderOut(nil) }
            panels = [:]
            return
        }
        for screen in NSScreen.screens {
            guard let display = screen.notchDisplayID else { continue }
            let geometry = screen.notchGeometry
            var situation = situation(on: display)
            // A line a few points tall is no target for a drag. The shelf's screen edge still is.
            if !geometry.hasNotch { situation.drag = nil }
            let presentation = NotchPriority.presentation(for: situation)

            // With no line to aim at, a display without a notch has nothing to point to either, and
            // an invisible strip there would only swallow clicks.
            let needsPanel = presentation != .nothing
                || (geometry.hasNotch && NotchPriority.respondsToHover(situation))
            guard needsPanel else {
                panels.removeValue(forKey: display)?.close(animated: true)
                continue
            }
            let panel = panels[display] ?? NotchPanel(geometry: geometry, events: events(for: display))
            panels[display] = panel
            panel.show(presentation, overFullScreen: NotchPriority.appearsOverFullScreen(situation),
                       respondsToHover: NotchPriority.respondsToHover(situation),
                       acceptsDrops: situation.drag != nil)
        }
    }

    private func events(for display: CGDirectDisplayID) -> NotchPanel.Events {
        NotchPanel.Events(
            hover: { [weak self] in self?.pointer(isInside: $0, display: display) },
            dragOver: { [weak self] in self?.dragMoved(over: $0, display: display) },
            drop: { [weak self] in self?.park($0) ?? false })
    }

    private static func displayUnderPointer() -> CGDirectDisplayID? {
        (ScreenPlacement.screenUnderPointer() ?? NSScreen.main)?.notchDisplayID
    }
}

private extension NSScreen {
    var notchDisplayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    var notchGeometry: NotchGeometry {
        NotchGeometry(frame: frame, safeAreaTop: safeAreaInsets.top, left: auxiliaryTopLeftArea,
                      right: auxiliaryTopRightArea, menuBarHeight: frame.maxY - visibleFrame.maxY)
    }
}
