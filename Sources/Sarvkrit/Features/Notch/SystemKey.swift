import AppKit

/// The volume and brightness keys, and what one press of each should do.
enum SystemKey: Equatable {
    case volumeUp, volumeDown, mute
    case brightnessUp, brightnessDown

    var isVolume: Bool { self == .volumeUp || self == .volumeDown || self == .mute }

    /// What macOS packs into a "system defined" event: the key in the top half, and whether it went
    /// down or up in the byte after.
    struct Press: Equatable {
        var key: SystemKey
        var isDown: Bool
    }

    static func press(subtype: Int, data1: Int) -> Press? {
        guard subtype == 8, let key = key(mediaCode: (data1 & 0xFFFF_0000) >> 16) else { return nil }
        return Press(key: key, isDown: (data1 & 0xFF00) >> 8 == 0x0A)
    }

    private static func key(mediaCode: Int) -> SystemKey? {
        switch mediaCode {
        case 0: return .volumeUp
        case 1: return .volumeDown
        case 2: return .brightnessUp
        case 3: return .brightnessDown
        case 7: return .mute
        default: return nil
        }
    }

    /// Some keyboards send brightness as an ordinary key instead.
    static func key(keyCode: Int64) -> SystemKey? {
        switch keyCode {
        case 144: return .brightnessUp
        case 145: return .brightnessDown
        default: return nil
        }
    }

    /// ⌥ with one of these keys opens System Settings, which is macOS's to do. ⌥⇧ is its quarter step.
    static func isShortcutToSettings(_ flags: CGEventFlags) -> Bool {
        flags.contains(.maskAlternate) && !flags.contains(.maskShift)
    }

    /// The same sixteen steps as macOS, landing on them rather than counting from wherever the level
    /// happened to be. ⌥⇧ divides each into four.
    static func step(_ level: Float, up: Bool, fine: Bool) -> Float {
        let steps: Float = fine ? 64 : 16
        // Nudged, so a level already on a step moves a whole one despite rounding in the hardware.
        let position = level * steps
        let next = up ? (position + 0.05).rounded(.down) + 1 : (position - 0.05).rounded(.up) - 1
        return min(1, max(0, next / steps))
    }
}
