import AppKit
import Darwin
import Foundation

/// Who asked the app to "open again".
///
/// Running a Spotlight or Shortcuts action sends the app a reopen event from the system's
/// action runner. The app answers a reopen by showing its window — right when you click the
/// Dock icon or launch it twice, wrong here: Spotlight's action would pop the settings window
/// every time it was prepared, which is every time Spotlight opened with it selected.
enum ReopenSource {
    /// The processes that run App Intents for Spotlight and Shortcuts.
    static let actionRunners: Set<String> = ["BackgroundShortcutRunner", "linkd"]

    /// Pure: whether a reopen from this process should show the window.
    static func shouldShowWindow(senderProcessName: String?) -> Bool {
        guard let name = senderProcessName else { return true }
        return !actionRunners.contains(name)
    }

    /// The short name of a process, or nil when it can't be read.
    static func processName(of pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: 256)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }

    /// The sender of the Apple Event being handled right now.
    static func currentSenderName() -> String? {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let pid = event?.attributeDescriptor(forKeyword: keySenderPIDAttr)?.int32Value ?? 0
        return processName(of: pid)
    }
}
