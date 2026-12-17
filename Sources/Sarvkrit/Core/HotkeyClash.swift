import Carbon.HIToolbox
import Foundation
import OSLog

/// Says so when a shortcut can't be claimed, rather than offering one that quietly does nothing
/// — another app, or another Sarvkrit shortcut, already holds the combination.
///
/// Once per clash: features re-register on every settings change (each keystroke in a prompt's
/// name), and the same message on every keystroke would be noise.
enum HotkeyClash {
    private static let log = Logger(subsystem: AppIdentity.logSubsystem, category: "Hotkeys")
    @MainActor private static var reported = Set<String>()

    static func report(_ status: OSStatus, shortcut: String, feature: String) {
        let key = "\(feature) \(shortcut)"
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard status != noErr else { reported.remove(key); return }
                guard reported.insert(key).inserted else { return }
                log.error("couldn't register \(feature, privacy: .public) \(shortcut, privacy: .public): \(status, privacy: .public)")
                guard !AppIdentity.isRunningTests else { return }
                ToastPresenter.shared.show("\(shortcut) is already in use. Change it in Settings → \(feature).",
                                           symbolName: "keyboard")
            }
        }
    }
}
