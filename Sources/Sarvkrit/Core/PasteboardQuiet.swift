import Foundation

/// A short window in which clipboard changes are not the user's.
///
/// Reading a selection by sending ⌘C puts the selection on the clipboard for a moment, and then
/// the old clipboard goes back. Neither is something the user copied, so clipboard history must
/// not keep them. Main thread only — the clipboard monitor polls there too.
enum PasteboardQuiet {
    private static var until = Date.distantPast

    static var isActive: Bool { Date() < until }

    static func begin(seconds: TimeInterval) {
        until = max(until, Date().addingTimeInterval(seconds))
    }

    static func end() {
        until = .distantPast
    }
}
