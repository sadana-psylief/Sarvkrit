import AppKit
import ApplicationServices
import Foundation

/// What was selected, and where — so the same place can be written back to.
struct Selection {
    let text: String
    /// The focused element, when Accessibility could read it; nil when ⌘C had to.
    /// Kept for reading only — see `replace`.
    let element: AXUIElement?
    /// The app the selection is in, to bring back to the front before replacing.
    let app: NSRunningApplication?
}

/// Reads — and replaces, by pasting — the text selected in the frontmost app.
///
/// **First Accessibility**, which asks the focused element for its selected text and leaves the
/// clipboard alone. **Then tmux**, in a terminal: its selection lives in tmux, out of reach of
/// both of the others (see `TmuxSelection`). Many apps — browsers' web content, Electron apps —
/// don't answer Accessibility, so **last the clipboard**: save it, press ⌘C, read, put the old clipboard back. Both copies happen inside
/// a `PasteboardQuiet` window so clipboard history keeps neither, and the restored clipboard is
/// marked transient so other clipboard managers skip it too.
enum SelectionReader {

    /// Calls back on the main thread with the selection, or nil when nothing is selected.
    static func read(completion: @escaping (String?) -> Void) {
        readSelection { completion($0?.text) }
    }

    /// The same, keeping where the text came from so `replace` can write back to it.
    static func readSelection(completion: @escaping (Selection?) -> Void) {
        let app = NSWorkspace.shared.frontmostApplication
        DispatchQueue.global(qos: .userInitiated).async {
            let viaAccessibility = accessibilitySelection()
            if let (text, element) = viaAccessibility, !text.isEmpty {
                return DispatchQueue.main.async { completion(Selection(text: text, element: element, app: app)) }
            }
            // In a terminal with nothing selected of its own, a tmux selection: the terminal
            // can't see it, so ⌘C would copy nothing.
            if let text = TmuxSelection.read(frontmostBundleID: app?.bundleIdentifier) {
                return DispatchQueue.main.async { completion(Selection(text: text, element: nil, app: app)) }
            }
            DispatchQueue.main.async {
                copySelection { text in
                    guard let text, !text.isEmpty else { return completion(nil) }
                    completion(Selection(text: text, element: nil, app: app))
                }
            }
        }
    }

    // MARK: - Replacing

    /// Puts `text` where `selection` was: brings its app back to the front, pastes with ⌘V,
    /// and puts the old clipboard back. Calls back on the main thread.
    ///
    /// **Always a paste, never an Accessibility write.** Apps built on web views — Microsoft
    /// Teams, Slack, browsers — accept a write to the selected text and report success while
    /// changing nothing, so the write cannot be trusted and there is no failure to fall back
    /// from. A paste goes through the app's own editing, which every text field handles.
    static func replace(_ selection: Selection, with text: String,
                        completion: @escaping (Bool) -> Void) {
        guard !AppIdentity.isRunningTests else { return completion(false) }
        bringToFront(selection.app) { isFront in
            // Pasting anyway would put the answer into whatever else is in front.
            guard isFront else { return completion(false) }
            pasteText(text, completion: completion)
        }
    }

    enum Activation: Equatable { case ready, wait, gaveUp }

    /// Whether the app being pasted into is in front yet, and whether to keep waiting for it.
    static func activation(frontmost: pid_t?, target: pid_t, expired: Bool) -> Activation {
        if frontmost == target { return .ready }
        return expired ? .gaveUp : .wait
    }

    /// Activation takes an unpredictable time, and a keystroke sent too early goes to the wrong
    /// app — so wait until it really is in front (the same reasoning as `Paster`), and call
    /// back with false if it never gets there.
    private static func bringToFront(_ app: NSRunningApplication?, timeout: TimeInterval = 0.8,
                                     then action: @escaping (Bool) -> Void) {
        guard let app, NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier
        else { return action(true) }
        app.activate()
        let deadline = Date().addingTimeInterval(timeout)
        func check() {
            switch activation(frontmost: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                              target: app.processIdentifier, expired: Date() >= deadline) {
            case .ready:
                // A moment for the app to restore focus to the text field inside it.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { action(true) }
            case .wait:
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: check)
            case .gaveUp:
                action(false)
            }
        }
        check()
    }

    private static func pasteText(_ text: String, completion: @escaping (Bool) -> Void) {
        let pasteboard = NSPasteboard.general
        waitForModifiersReleased {
            let saved = snapshot(of: pasteboard)
            PasteboardQuiet.begin(seconds: 1.5)
            pasteboard.clearContents()
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            item.setData(Data(), forType: transientType)
            pasteboard.writeObjects([item])
            postKey(9)   // ⌘V
            // The app reads the clipboard when it handles ⌘V; give it time before taking it back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                restore(saved, to: pasteboard)
                PasteboardQuiet.begin(seconds: 0.5)
                completion(true)
            }
        }
    }

    // MARK: - Accessibility

    /// Off the main thread: AX calls block on the target app (each capped by `AX`'s timeout).
    private static func accessibilitySelection() -> (String, AXUIElement)? {
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
                AX.systemWide(), kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let element = focused as! AXUIElement   // checked by type id above
        AXUIElementSetMessagingTimeout(element, 0.25)
        guard let text = AX.string(element, kAXSelectedTextAttribute) else { return nil }
        return (text, element)
    }

    // MARK: - Clipboard

    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let copyTimeout: TimeInterval = 0.6

    private static func copySelection(completion: @escaping (String?) -> Void) {
        guard !AppIdentity.isRunningTests else { return completion(nil) }
        let pasteboard = NSPasteboard.general
        waitForModifiersReleased {
            let saved = snapshot(of: pasteboard)
            let before = pasteboard.changeCount
            PasteboardQuiet.begin(seconds: copyTimeout + 0.5)
            postKey(8)   // ⌘C

            let deadline = Date().addingTimeInterval(copyTimeout)
            func check() {
                if pasteboard.changeCount != before {
                    let text = pasteboard.string(forType: .string)
                    restore(saved, to: pasteboard)
                    // Long enough for the monitor's next poll to see the restore as handled.
                    PasteboardQuiet.begin(seconds: 0.5)
                    completion(text)
                } else if Date() >= deadline {
                    // Nothing was copied in time, so take it as nothing selected. A slow app may
                    // still copy: keep watching a little longer, and put the clipboard back if so.
                    completion(nil)
                    PasteboardQuiet.begin(seconds: lateCopyWindow + 0.5)
                    restoreIfCopiedLate(saved, before: before, until: Date().addingTimeInterval(lateCopyWindow))
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: check)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: check)
        }
    }

    private static let lateCopyWindow: TimeInterval = 1.5

    private static func restoreIfCopiedLate(_ saved: [[NSPasteboard.PasteboardType: Data]],
                                            before: Int, until deadline: Date) {
        let pasteboard = NSPasteboard.general
        if pasteboard.changeCount != before {
            restore(saved, to: pasteboard)
            PasteboardQuiet.begin(seconds: 0.5)
        } else if Date() < deadline {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                restoreIfCopiedLate(saved, before: before, until: deadline)
            }
        }
    }

    /// The shortcut that started this is still held; ⌘C with ⌃⌥ down is a different shortcut.
    private static func waitForModifiersReleased(timeout: TimeInterval = 0.8,
                                                 then action: @escaping () -> Void) {
        let deadline = Date().addingTimeInterval(timeout)
        func check() {
            let held = CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand])
            if held.isEmpty || Date() >= deadline {
                action()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: check)
            }
        }
        check()
    }

    /// ⌘ plus a key: 8 is C, 9 is V.
    private static func postKey(_ key: CGKeyCode) {
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        // So Sarvkrit's own keyboard features let it through untouched.
        EventTapService.tagAsSynthetic(down)
        EventTapService.tagAsSynthetic(up)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    /// Every item, every format, as raw data.
    private static func snapshot(of pasteboard: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (pasteboard.pasteboardItems ?? []).map { item in
            var formats: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { formats[type] = data }
            }
            return formats
        }
    }

    private static func restore(_ saved: [[NSPasteboard.PasteboardType: Data]], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !saved.isEmpty else { return }
        let items = saved.map { formats -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in formats { item.setData(data, forType: type) }
            item.setData(Data(), forType: transientType)
            return item
        }
        pasteboard.writeObjects(items)
    }
}
