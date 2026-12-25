import AppKit
import CoreAudio

/// Catches the volume and brightness keys, does what they ask, and says what the level is now.
///
/// **It only takes a key it can act on.** Anything else, such as a monitor whose speakers have no
/// volume of their own, goes to macOS untouched, with macOS's own display. The same happens the moment
/// a change fails, so the worst case is what the Mac did before.
///
/// It has an event tap of its own, so if macOS switches this one off for being slow, the features that
/// handle typing keep theirs. It does not make this free: key presses still pass through here, so
/// `handle` must stay quick.
final class SystemKeyHandler: EventTapSubscriber {
    /// On the main thread. The display is nil for the volume, which belongs to no display.
    var onChange: ((NotchPriority.Level, CGDirectDisplayID?) -> Void)?

    let eventMask = CGEventMask(1 << 14) | Sarvkrit.eventMask(.keyDown)
    private static let systemDefined: UInt32 = 14

    private let tap = EventTapService()
    private let devices = AudioDeviceMonitor()
    /// Core Audio can block, and the tap runs in the path of every key press.
    private let queue = DispatchQueue(label: "\(AppIdentity.bundleID).system-keys", qos: .userInteractive)

    /// Written on main, where the tap reads them.
    private var canSetVolume = false
    private var canMute = false
    /// The level last asked for. Hardware can take a moment to report a change back, and holding the
    /// key down would otherwise keep starting again from the old one. Only touched on `queue`.
    private var lastTarget: (level: Float, at: Date)?

    /// False when macOS refused, which means Accessibility access is missing.
    @discardableResult
    func start() -> Bool {
        guard !tap.isRunning else { return true }
        devices.onChange = { [weak self] _ in self?.lookAtOutput() }
        devices.start()
        return tap.setSubscribers([self])
    }

    func stop() {
        guard tap.isRunning else { return }
        tap.stop()
        devices.stop()
        canSetVolume = false
        canMute = false
    }

    private func lookAtOutput() {
        let output = AudioSystem.defaultDevice(.output)
        let scope = kAudioObjectPropertyScopeOutput
        let volume = output.map {
            AudioSystem.isSettable($0, kAudioDevicePropertyVolumeScalar, scope: scope)
        } ?? false
        let mute = output.map { AudioSystem.isSettable($0, kAudioDevicePropertyMute, scope: scope) } ?? false
        DispatchQueue.main.async {
            self.canSetVolume = volume
            self.canMute = mute
        }
    }

    // MARK: The tap

    func handle(event: CGEvent, type: CGEventType) -> EventDecision {
        guard let press = Self.press(event, type), !SystemKey.isShortcutToSettings(event.flags) else {
            return .pass
        }
        let isFine = event.flags.contains([.maskAlternate, .maskShift])
        if press.key.isVolume {
            guard canSetVolume, press.key != .mute || canMute else { return .pass }
            if press.isDown { queue.async { self.changeVolume(press.key, isFine: isFine) } }
            return .swallow
        }
        guard let display = Self.builtInDisplay, let level = BrightnessControl.readDisplayServices(display)
        else { return .pass }
        guard press.isDown else { return .swallow }
        let next = SystemKey.step(level, up: press.key == .brightnessUp, fine: isFine)
        guard BrightnessControl.writeDisplayServices(display, next) else { return .pass }
        onChange?(.init(kind: .brightness, value: Double(next)), display)
        return .swallow
    }

    private static func press(_ event: CGEvent, _ type: CGEventType) -> SystemKey.Press? {
        if type == .keyDown {
            return SystemKey.key(keyCode: event.getIntegerValueField(.keyboardEventKeycode))
                .map { SystemKey.Press(key: $0, isDown: true) }
        }
        guard type.rawValue == systemDefined, let event = NSEvent(cgEvent: event) else { return nil }
        return SystemKey.press(subtype: Int(event.subtype.rawValue), data1: event.data1)
    }

    /// Only the Mac's own screen. macOS sets the others that listen to these keys itself, and a monitor
    /// asked over its cable is too slow to follow a key held down.
    private static var builtInDisplay: CGDirectDisplayID? {
        DisplayList.current().first(where: \.isBuiltIn)?.id
    }

    private func changeVolume(_ key: SystemKey, isFine: Bool) {
        let scope = kAudioObjectPropertyScopeOutput
        guard let output = AudioSystem.defaultDevice(.output),
              let reported = AudioSystem.volume(output, scope: scope) else { return giveUpOnVolume() }
        let wasMuted = AudioSystem.mute(output, scope: scope) ?? false

        if key == .mute {
            guard AudioSystem.setMute(!wasMuted, on: output, scope: scope) else { return giveUpOnVolume() }
            return report(reported, isMuted: !wasMuted)
        }
        let current = lastTarget.flatMap { Date().timeIntervalSince($0.at) < 0.5 ? $0.level : nil } ?? reported
        let next = SystemKey.step(current, up: key == .volumeUp, fine: isFine)
        guard AudioSystem.setVolume(next, on: output, scope: scope) else { return giveUpOnVolume() }
        lastTarget = (next, Date())
        if wasMuted { AudioSystem.setMute(false, on: output, scope: scope) }
        report(next, isMuted: false)
    }

    private func report(_ level: Float, isMuted: Bool) {
        DispatchQueue.main.async {
            self.onChange?(.init(kind: .volume, value: Double(level), isMuted: isMuted), nil)
        }
    }

    /// From the next press on, macOS has the keys back. A new output is looked at afresh.
    private func giveUpOnVolume() {
        DispatchQueue.main.async { self.canSetVolume = false }
    }
}
