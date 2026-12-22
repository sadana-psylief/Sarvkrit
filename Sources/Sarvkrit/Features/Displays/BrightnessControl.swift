import AppKit
import CoreGraphics
import os

/// Reads and writes display brightness, through whichever channel a display answers on.
///
/// **`DisplayServices` is a private framework**, resolved with `dlopen`/`dlsym` rather than linked,
/// so a macOS release that removes it degrades to the gamma fallback instead of failing to launch.
/// Like the temperature sensors it is undocumented but unprivileged: no root, no prompt, nothing
/// leaves the Mac. macOS ships no public API for setting the brightness of a display.
///
/// Third-party monitors are asked over the video cable, through `MonitorLink`. That one is slow and
/// can fail by hanging instead of returning, so it never runs here: this type remembers what each
/// monitor last answered, and `askMonitors` is how it finds out. Until a monitor has answered it has
/// no brightness to show, and if it never does it falls to gamma, which works everywhere and says
/// what it is.
///
/// Call everything from the main thread.
final class BrightnessControl {
    private let log = Logger(subsystem: AppIdentity.logSubsystem, category: "Displays")

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private struct Symbols {
        let get: GetBrightness
        let set: SetBrightness
    }

    private static let symbols: Symbols? = {
        guard let handle = dlopen(
            "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
            RTLD_LAZY) else { return nil }
        guard let get = dlsym(handle, "DisplayServicesGetBrightness"),
              let set = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        return Symbols(get: unsafeBitCast(get, to: GetBrightness.self),
                       set: unsafeBitCast(set, to: SetBrightness.self))
    }()

    /// Gamma dimming for displays with no reachable backlight, keyed by display.
    ///
    /// **A gamma table outlives the process that set it.** If Sarvkrit is killed while a display is
    /// dimmed, that display stays dimmed with nothing on screen to explain why — the same class of
    /// problem as leaving a Mac unable to sleep, and handled the same way.
    private var gammaFactors: [CGDirectDisplayID: Float] = [:]

    /// Whether *Sarvkrit* currently has a display dimmed, persisted so the answer survives a crash.
    ///
    /// This is load-bearing, and getting it wrong is worse than the problem it solves.
    /// `CGDisplayRestoreColorSyncSettings()` does not undo "our" gamma — it resets the transfer
    /// function to the ColorSync profile's, discarding whatever *anything* had loaded. Calling it
    /// unconditionally at launch would mean Sarvkrit starting up wipes the display state of every
    /// calibration tool and every f.lux-style app on the Mac, for users who have never switched
    /// Displays on at all.
    ///
    /// So the restore is gated on this marker, exactly the way `SleepDisableFlag` only puts back a
    /// setting it can prove it was the one to change.
    private let defaults: UserDefaults
    private static let dimmedKey = "displays.gammaDimmed"

    private var hasDimmed: Bool {
        get { defaults.bool(forKey: Self.dimmedKey) }
        set {
            guard defaults.bool(forKey: Self.dimmedKey) != newValue else { return }
            defaults.set(newValue, forKey: Self.dimmedKey)
        }
    }

    private let link: MonitorLink
    private let readBacklight: (CGDirectDisplayID) -> Float?
    private let identify: (CGDirectDisplayID) -> MonitorIdentity

    /// - Parameters:
    ///   - readBacklight: how to read a display macOS can control itself. Injected, like `identify`,
    ///     so the monitor path can be tested without a monitor.
    init(defaults: UserDefaults = .standard,
         link: MonitorLink = MonitorLink(),
         readBacklight: @escaping (CGDirectDisplayID) -> Float? = BrightnessControl.readDisplayServices,
         identify: @escaping (CGDirectDisplayID) -> MonitorIdentity = { MonitorIdentity(display: $0) }) {
        self.defaults = defaults
        self.link = link
        self.readBacklight = readBacklight
        self.identify = identify
        link.onSilence = { [weak self] id in
            guard let self, self.asked.contains(id) else { return }
            self.record(.silent, for: id)
            self.onMonitorLost?()
        }
        link.onStuck = { [weak self] in
            guard let self else { return }
            for id in self.asked { self.record(.stuck, for: id) }
            self.onMonitorLost?()
        }
    }

    private var channels: [CGDirectDisplayID: BrightnessChannel] = [:]

    /// What each monitor said when it was last asked.
    private var answers: [CGDirectDisplayID: MonitorAnswer] = [:]
    /// Monitors a question has gone out to, answered or not.
    private var asked: Set<CGDirectDisplayID> = []
    /// Monitors whose slider has moved since the last question went out. The answer to that
    /// question is older than the slider, and must not drag it back.
    private var movedSinceAsking: Set<CGDirectDisplayID> = []
    /// Which question the next answer should belong to. Anything older is about displays that may
    /// have been unplugged since.
    private var question = 0

    /// A monitor that was under control no longer is, and its slider now means something else.
    var onMonitorLost: (() -> Void)?

    // MARK: - Channels

    func channel(for display: ConnectedDisplay) -> BrightnessChannel {
        if let known = channels[display.id] { return known }
        let chosen = BrightnessChannel.choose(.init(
            isBuiltIn: display.isBuiltIn,
            respondsToDisplayServices: readBacklight(display.id) != nil,
            respondsToDDC: monitorBrightness(display.id) != nil))
        channels[display.id] = chosen
        return chosen
    }

    /// Forgets what it learned, for when displays are plugged or unplugged.
    func invalidate() {
        channels.removeAll()
        answers.removeAll()
        asked.removeAll()
        question += 1
    }

    // MARK: - Monitors

    /// Asks every external monitor for its brightness, and calls back once they have all answered
    /// or been given up on. Only external displays macOS can't set itself: an Apple display has a
    /// better channel, and the built-in panel has nobody to ask.
    func askMonitors(_ displays: [ConnectedDisplay], completion: @escaping () -> Void) {
        let monitors = displays.filter {
            !$0.isBuiltIn && channel(for: $0) != .displayServices
        }
        guard !monitors.isEmpty else { return completion() }

        asked = Set(monitors.map(\.id))
        movedSinceAsking.removeAll()
        question += 1
        let token = question
        let identified = monitors.map {
            MonitorMatching.Display(id: $0.id, identity: identify($0.id))
        }
        link.ask(identified) { [weak self] answers in
            guard let self, self.question == token else { return }
            for (id, answer) in answers { self.record(answer, for: id) }
            completion()
        }
    }

    /// Lets go of the monitors. A backlight stays where it was put, exactly as it would after using
    /// the monitor's own buttons, and as the built-in panel's does.
    func disconnectMonitors() {
        link.disconnect()
        invalidate()
    }

    /// What a monitor answered. Nil for a display that is not asked, or has not answered yet.
    func answer(from display: ConnectedDisplay) -> MonitorAnswer? {
        answers[display.id]
    }

    /// A question is out and there is nothing to show yet.
    func isWaiting(for display: ConnectedDisplay) -> Bool {
        asked.contains(display.id) && answers[display.id] == nil
    }

    private func monitorBrightness(_ id: CGDirectDisplayID) -> DDCBrightness? {
        guard case .brightness(let brightness)? = answers[id] else { return nil }
        return brightness
    }

    private func record(_ answer: MonitorAnswer, for id: CGDirectDisplayID) {
        if case .brightness(var fresh) = answer {
            if movedSinceAsking.contains(id), let ours = monitorBrightness(id) {
                fresh.current = min(ours.current, fresh.maximum)
            }
            answers[id] = .brightness(fresh)
            // It was dimmed while it could not be reached. Leaving that in place would put a dark
            // picture behind a backlight slider that knows nothing about it.
            undim(id)
        } else {
            answers[id] = answer
        }
        channels[id] = nil
    }

    // MARK: - Reading and writing

    /// 0…1, or `nil` where the display has no readable brightness.
    func brightness(of display: ConnectedDisplay) -> Float? {
        switch channel(for: display) {
        case .displayServices:
            return readBacklight(display.id)
        case .ddc:
            return monitorBrightness(display.id)?.fraction
        case .gamma:
            // Not full, not anything: whether this slider will be a backlight or a dimmer is not
            // known until the monitor answers, and they do not start from the same place.
            guard !isWaiting(for: display) else { return nil }
            // The dim factor *is* the brightness as far as the user is concerned, and it starts at
            // full because that is the state the Mac was found in.
            return gammaFactors[display.id].map { max(Self.minimumGamma, $0) } ?? 1
        case .unavailable:
            return nil
        }
    }

    func setBrightness(_ value: Float, for display: ConnectedDisplay) {
        let clamped = min(1, max(0, value))
        switch channel(for: display) {
        case .displayServices:
            _ = Self.symbols?.set(display.id, clamped)
        case .ddc:
            guard var brightness = monitorBrightness(display.id) else { return }
            let raw = brightness.raw(for: clamped)
            // A drag passes through many positions that round to one setting.
            guard raw != brightness.current else { return }
            movedSinceAsking.insert(display.id)
            brightness.current = raw
            answers[display.id] = .brightness(brightness)
            link.setBrightness(raw, on: display.id)
        case .gamma:
            applyGamma(clamped, to: display.id)
        case .unavailable:
            break
        }
    }

    static func readDisplayServices(_ id: CGDirectDisplayID) -> Float? {
        guard let symbols else { return nil }
        var value: Float = 0
        guard symbols.get(id, &value) == 0 else { return nil }
        // A display that does not support this reports success and leaves the value untouched on
        // some machines, so an exact zero is treated as no answer. The cost of being wrong is a
        // display that falls back to gamma; the cost the other way is a slider pinned at 0%.
        guard value > 0 else { return nil }
        return value
    }

    // MARK: - Gamma

    /// Scales the whole transfer function. `CGSetDisplayTransferByFormula` is public API.
    private func applyGamma(_ factor: Float, to id: CGDirectDisplayID) {
        // Never fully black: a display at 0 with no way to see the slider that got it there is a
        // trap, and the user's next move would have to be blind. `DisplaysFeature` clamps the value
        // it reports to the same floor, so the label and the picture agree.
        let scale = max(Self.minimumGamma, factor)
        gammaFactors[id] = factor
        // Written *before* the table is set, so a crash between the two lines still leaves the
        // marker that gets it cleaned up.
        hasDimmed = true
        CGSetDisplayTransferByFormula(id,
                                      0, scale, 1,
                                      0, scale, 1,
                                      0, scale, 1)
    }

    /// Undoes the dimming on one display and leaves it on the others.
    ///
    /// There is no way to restore a single display's own table, only all of them at once, so the
    /// rest are dimmed again straight afterwards.
    private func undim(_ id: CGDirectDisplayID) {
        guard gammaFactors[id] != nil else { return }
        var others = gammaFactors
        others[id] = nil
        restoreGamma()
        for (other, factor) in others { applyGamma(factor, to: other) }
    }

    /// The lowest the gamma fallback will go. See `applyGamma`.
    static let minimumGamma: Float = 0.15

    /// Puts every display's gamma back — but only if Sarvkrit is what dimmed it.
    ///
    /// Called on `deactivate()` and at launch. The launch call is the one that matters: it clears a
    /// table left behind by a crash, which nothing else would ever undo. It is also the one that
    /// must not fire otherwise, because the call resets far more than Sarvkrit set — see
    /// `hasDimmed`.
    func restoreGamma() {
        guard hasDimmed || !gammaFactors.isEmpty else { return }
        gammaFactors.removeAll()
        hasDimmed = false
        CGDisplayRestoreColorSyncSettings()
    }
}
