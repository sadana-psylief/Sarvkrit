import Foundation

/// How a given display's brightness can be changed, if at all.
///
/// Three mechanisms, none of them universal, and which one applies depends on the display rather
/// than on the Mac. Choosing between them is a pure decision so that it is a test table rather than
/// something reproducible only with a particular monitor plugged in — the situation that makes
/// display code hard to work on.
enum BrightnessChannel: Equatable {
    /// `DisplayServices`. The built-in panel, Apple externals, and a few others such as LG's
    /// UltraFine. Real brightness on those, and the only channel that can raise it as well as lower
    /// it. On other monitors macOS can claim it and move nothing: see `choose`.
    case displayServices
    /// DDC/CI, through `MonitorLink`. The standard for third-party monitors, spoken over the video
    /// cable itself, so it moves the monitor's own backlight exactly as its buttons would.
    case ddc
    /// Gamma tables. Not brightness at all: it darkens the *picture* the Mac sends. Works on any
    /// display, and cannot make one brighter than its own setting, which is why it is last.
    case gamma
    /// Nothing worked. The panel shows the display and says so rather than offering a slider that
    /// does nothing.
    case unavailable

    /// What a display can actually do, established once by probing.
    struct Capabilities: Equatable {
        var isBuiltIn: Bool
        /// Made by Apple, where macOS's word on brightness can be taken as it is.
        var isApple: Bool = false
        /// macOS says it can set this display's brightness. A claim, not a fact.
        var respondsToDisplayServices: Bool
        /// Whether the display is being driven in HDR, which is where that claim is not believed.
        var isInHDRMode: Bool = false
        var respondsToDDC: Bool
        /// Gamma is available for any display the Mac is driving, so this is false only where the
        /// display has gone away between probing and asking.
        var supportsGamma: Bool = true
    }

    /// Real brightness before apparent brightness, always.
    ///
    /// The order is not preference, it is honesty: `displayServices` and `ddc` move the backlight,
    /// so 50% looks like 50% and the display's own controls agree with Sarvkrit. Gamma only dims
    /// the signal — the backlight stays where it was, black stops being black, and the display's
    /// own menu still says 100%. It is a real fallback and a poor substitute, so it is used only
    /// when neither real channel answers.
    ///
    /// Between those two, the monitor's own answer beats macOS's claim to control it. An LG HDR
    /// WQHD in HDR mode was seen to accept every `DisplayServices` value, read each one back, and
    /// stay at 26% throughout. Only Apple's own displays are taken at macOS's word.
    static func choose(_ capabilities: Capabilities) -> BrightnessChannel {
        let isApples = capabilities.isBuiltIn || capabilities.isApple
        if isApples, capabilities.respondsToDisplayServices { return .displayServices }
        // Never for the built-in panel: it has no DDC, and probing it wastes an I²C round trip on
        // every display refresh.
        if !capabilities.isBuiltIn, capabilities.respondsToDDC { return .ddc }
        // The monitor didn't answer, so macOS's claim is all there is. It is real on an LG
        // UltraFine. In HDR it is the claim that was caught being false, and dimming that says it
        // is dimming beats a slider that moves nothing.
        if capabilities.respondsToDisplayServices, !capabilities.isInHDRMode {
            return .displayServices
        }
        if capabilities.supportsGamma { return .gamma }
        return .unavailable
    }

    /// Whether this channel can make a display brighter than the state the Mac found it in.
    ///
    /// The one thing the UI must not get wrong. A gamma slider that starts at 100% and only goes
    /// down is honest; one that pretends the top half does something is not.
    var canIncreaseBeyondCurrent: Bool {
        switch self {
        case .displayServices, .ddc: return true
        case .gamma, .unavailable: return false
        }
    }

    /// Why a slider is not a real brightness control, in one line that fits under it.
    ///
    /// Where a monitor was asked and did not oblige, the reason is worth more than the general
    /// statement: "no answer" sends someone to the DDC/CI switch in the monitor's own menu, which
    /// is often all that is wrong.
    func explanation(after answer: MonitorAnswer?) -> String? {
        guard self == .gamma else { return explanation }
        switch answer {
        case .silent?: return "Dims the picture — the monitor didn't answer. Is DDC/CI on in its menu?"
        case .twins?: return "Dims the picture — two identical monitors can't be told apart"
        case .stuck?: return "Dims the picture — the monitor connection stopped responding"
        case .unsupported?: return "Dims the picture — the monitor has no brightness control to use"
        case .unreachable?: return "Dims the picture — no way to reach this monitor's own controls"
        case .brightness?, nil: return explanation
        }
    }

    var explanation: String? {
        switch self {
        case .displayServices, .ddc: return nil
        case .gamma: return "Dims the picture — this display has no brightness control macOS can reach"
        case .unavailable: return "Brightness can't be changed on this display"
        }
    }
}
