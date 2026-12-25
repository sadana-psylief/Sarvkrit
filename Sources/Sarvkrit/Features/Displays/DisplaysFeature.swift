import AppKit
import Combine
import Foundation
import SwiftUI
import os

/// Brightness for every connected display, from the menu bar.
///
/// macOS puts the built-in panel's brightness on the keyboard and in Control Center, and gives an
/// external monitor nothing at all — the keys do not reach it, and the only control is a physical
/// button on the monitor's own bezel. This is that control, for whichever displays can be reached.
///
/// How a display is reached differs per display and is not always real brightness; `BrightnessChannel`
/// is where that decision lives, and the panel says which one it landed on when it matters.
final class DisplaysFeature: Feature, ObservableObject {
    let id = "displays"
    let category = FeatureCategory.system
    let title = "Displays"
    let summary = "Set the brightness of every screen"
    let details = """
        Adjusts the brightness of each connected display from the Sarvkrit menu, including \
        externals, which the brightness keys don't reach.

        How far it can go depends on the display. The built-in panel and some Apple externals have \
        a backlight macOS can set directly. Most other monitors take the same instruction over the \
        video cable, and the slider then moves the monitor's own brightness, as its buttons would. \
        If yours doesn't answer, look for a DDC/CI switch in its menu.

        Everything else falls back to dimming the picture Sarvkrit sends, which works on any \
        display but can only make it darker than the setting on the monitor itself — the panel \
        says so on any display where that is what is happening.

        Dimming the picture is undone the moment the feature is switched off, when Sarvkrit quits, \
        and at the next launch if Sarvkrit was killed while a display was dim. A real brightness \
        setting stays where you left it.
        """
    let symbolName = "display.2"
    /// Nothing to ask for: reading and setting brightness needs no permission of any kind.
    let requirements: Set<Requirement> = []

    @Published private(set) var displays: [ConnectedDisplay] = []
    /// What each slider shows. Held here rather than read from the display on every redraw — a
    /// `DisplayServices` round trip inside `body` would run on the main thread on every frame of a
    /// drag.
    @Published private(set) var levels: [CGDirectDisplayID: Float] = [:]

    private let log = Logger(subsystem: AppIdentity.logSubsystem, category: "Displays")
    private let control: BrightnessControl
    private var reconfigurationObserver: NSObjectProtocol?

    private(set) var isRunning = false
    /// Bumped whenever an answer already on its way would be about the wrong moment: a newer
    /// question, a changed set of displays, the feature switched off.
    private var generation = 0

    /// When to try again with a monitor that didn't answer. One that is waking up can take seconds
    /// to start listening after macOS has already announced it. After these it is left alone until
    /// the panel is next opened or a display is plugged in.
    private static let retryDelays: [TimeInterval] = [3, 10]

    /// How long a monitor that was just plugged in gets to wake up, and how often it is asked
    /// meanwhile. It is asked again even once it has answered, because its first answer can be
    /// wrong: an LG HDR WQHD plugged back in at 41% said 100%, and 41% two seconds later.
    struct Settling {
        var duration: TimeInterval = 12
        var interval: TimeInterval = 2
    }
    private let settling: Settling
    /// Which plugging-in the settling timer belongs to.
    private var settlingRound = 0
    private let connectedDisplays: () -> [ConnectedDisplay]

    /// - Parameters:
    ///   - connectedDisplays: injected, like `settling`, so plugging a monitor in can be tested
    ///     without one.
    init(control: BrightnessControl,
         connectedDisplays: @escaping () -> [ConnectedDisplay] = DisplayList.current,
         settling: Settling = Settling()) {
        self.control = control
        self.connectedDisplays = connectedDisplays
        self.settling = settling
        // Before anything else, and whether or not the feature is switched on: this clears a gamma
        // table left behind by a crash, and only this app knows to look. A user whose screen came
        // back dim after a crash would have no way to connect it to Sarvkrit.
        //
        // It is a no-op unless Sarvkrit is what dimmed something — see `BrightnessControl.hasDimmed`
        // for why that gate is the difference between fixing our own mess and wiping everyone
        // else's display calibration on every launch.
        control.restoreGamma()
        control.onMonitorLost = { [weak self] in
            MainActor.assumeIsolated { self?.monitorWasLost() }
        }
    }

    convenience init(defaults: UserDefaults = .standard, link: MonitorLink = MonitorLink()) {
        self.init(control: BrightnessControl(defaults: defaults, link: link))
    }

    func activate() {
        isRunning = true
        refresh()
        observeReconfiguration()
    }

    func deactivate() {
        isRunning = false
        generation += 1
        if let reconfigurationObserver {
            NotificationCenter.default.removeObserver(reconfigurationObserver)
            self.reconfigurationObserver = nil
        }
        // Off means off: any display Sarvkrit was dimming goes straight back to what it was.
        control.restoreGamma()
        control.disconnectMonitors()
        MainActor.assumeIsolated {
            displays = []
            levels = [:]
        }
    }

    /// Re-reads which displays exist and where their brightness is.
    ///
    /// The displays macOS can answer for are read at once. External monitors are asked over the
    /// cable, and fill in when they reply.
    func refresh() {
        let connected = connectedDisplays()
        MainActor.assumeIsolated {
            displays = connected
            // The settings pane lists the displays while the feature is off, too. Off means off:
            // nothing is sent down a cable until it is switched on.
            if isRunning { askMonitors(retrying: Self.retryDelays[...]) }
            readLevels()
        }
    }

    @MainActor
    private func askMonitors(retrying delays: ArraySlice<TimeInterval>) {
        generation += 1
        let token = generation
        control.askMonitors(displays) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == token else { return }
                self.readLevels()
                if self.control.settlingDisplays.isEmpty {
                    self.retryIfSilent(after: delays)
                } else {
                    self.askAgainWhileSettling()
                }
            }
        }
    }

    @MainActor
    private func retryIfSilent(after delays: ArraySlice<TimeInterval>) {
        guard let delay = delays.first,
              displays.contains(where: { control.answer(from: $0) == .silent }) else { return }
        let token = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isRunning, self.generation == token else { return }
                self.askMonitors(retrying: delays.dropFirst())
            }
        }
    }

    @MainActor
    private func askAgainWhileSettling() {
        let token = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + settling.interval) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isRunning, self.generation == token,
                      !self.control.settlingDisplays.isEmpty else { return }
                self.askMonitors(retrying: Self.retryDelays[...])
            }
        }
    }

    /// Starts the wait for monitors that have just appeared, and ends it whatever they do.
    @MainActor
    private func settle(_ ids: Set<CGDirectDisplayID>) {
        settlingRound += 1
        guard !ids.isEmpty else { return }
        // A little under the interval, so that an answer to the very next question can count.
        control.beginSettling(ids, timeBetweenAnswers: settling.interval * 0.75)
        let round = settlingRound
        DispatchQueue.main.asyncAfter(deadline: .now() + settling.duration) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isRunning, self.settlingRound == round else { return }
                self.control.finishSettling()
                self.readLevels()
                self.askMonitors(retrying: Self.retryDelays[...])
            }
        }
    }

    @MainActor
    private func monitorWasLost() {
        guard isRunning else { return }
        readLevels()
        retryIfSilent(after: Self.retryDelays[...])
    }

    @MainActor
    private func readLevels() {
        var current: [CGDirectDisplayID: Float] = [:]
        for display in displays {
            current[display.id] = control.brightness(of: display)
        }
        levels = current
    }

    func channel(for display: ConnectedDisplay) -> BrightnessChannel {
        control.channel(for: display)
    }

    func isWaiting(for display: ConnectedDisplay) -> Bool {
        control.isWaiting(for: display)
    }

    /// A monitor that would be asked over the cable, and hasn't been because the feature is off.
    func isUnasked(_ display: ConnectedDisplay) -> Bool {
        !isRunning && control.isAskedOverCable(display)
    }

    /// What to say under a display's slider, where there is something to say.
    func explanation(for display: ConnectedDisplay) -> String? {
        if control.isWaiting(for: display) { return "Asking the monitor…" }
        return control.channel(for: display).explanation(after: control.answer(from: display))
    }

    func setBrightness(_ value: Float, for display: ConnectedDisplay) {
        guard !control.isWaiting(for: display) else { return }
        control.setBrightness(value, for: display)
        // Reported back at the floor the gamma channel actually applies, not at what was asked for.
        // Dragging to 0 on a dimmed display leaves the screen at 15%, and a label reading "0%" over
        // a visibly lit screen is the panel lying about what it did.
        //
        // A monitor's own setting is reported the same way, as the step it was rounded to.
        let applied: Float
        switch control.channel(for: display) {
        case .gamma: applied = max(BrightnessControl.minimumGamma, value)
        case .ddc: applied = control.brightness(of: display) ?? value
        case .displayServices, .unavailable: applied = value
        }
        MainActor.assumeIsolated { levels[display.id] = applied }
    }

    /// Displays come and go, and a stale list means a slider driving a display that is no longer
    /// there. `NSApplication.didChangeScreenParametersNotification` is the documented signal.
    private func observeReconfiguration() {
        guard reconfigurationObserver == nil else { return }
        reconfigurationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    @MainActor
    func screensChanged() {
        // The same notification announces a new resolution, a moved Dock and a change in HDR
        // headroom, sometimes in bursts. None of those is a reason to go back to the monitors,
        // or to take a slider away from under a finger while they are asked again.
        let connected = connectedDisplays()
        guard connected != displays else { return }
        let ids = Set(connected.map(\.id))
        let arrived = ids.subtracting(displays.map(\.id))
        let stillSettling = control.settlingDisplays.intersection(ids)
        // What a display can do is a property of that display, so the answers have to be
        // thrown away when the set of displays changes.
        control.invalidate()
        settle(arrived.union(stillSettling))
        refresh()
    }

    @MainActor
    func makeDetailView() -> AnyView? {
        AnyView(DisplaysDetailView(feature: self))
    }

    @MainActor
    func trayPanels() -> [TrayPanel] {
        [TrayPanel(id: "displays", title: "Displays", symbolName: "display.2", accessory: LiveValue(source: self) {
            // With several, no one number is right.
            guard $0.displays.count == 1, let level = $0.levels[$0.displays[0].id] else { return nil }
            return MetricFormatting.percent(Double(level) * 100)
        }) {
            DisplaysPanelView(feature: self)
        }]
    }
}
