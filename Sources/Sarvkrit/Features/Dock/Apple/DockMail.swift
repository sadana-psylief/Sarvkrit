import AppKit
import Foundation

enum DockMail {
    struct Reading {
        var count: Int?
        var caption: String
    }

    /// Does not launch Mail. If it isn't running, there is nothing to ask it.
    static func unread() -> Reading {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail")
        guard !running.isEmpty else { return Reading(count: nil, caption: "Mail isn’t open") }
        let source = "tell application \"Mail\" to unread count of inbox"
        var error: NSDictionary?
        let script = NSAppleScript(source: source)
        let result = script?.executeAndReturnError(&error)
        if error != nil { return Reading(count: nil, caption: "Allow Automation") }
        return Reading(count: Int(result?.int32Value ?? 0), caption: "Unread")
    }
}
