import Foundation

/// Reads the text selected inside tmux.
///
/// A tmux selection lives in tmux, not in the terminal: Accessibility and ⌘C see only the
/// terminal's own selection, so neither finds it. tmux is asked directly instead — copy the
/// selection into a tmux buffer with the system clipboard switched off for that one command,
/// read the buffer, delete it. The selection stays on screen and the clipboard is untouched.
///
/// Asked only after Accessibility found nothing, and only when tmux was used in the last two
/// minutes — the terminal in front may be a window without tmux.
enum TmuxSelection {
    static let terminalBundleIDs: Set<String> = [
        "com.mitchellh.ghostty", "com.apple.Terminal", "com.googlecode.iterm2",
        "net.kovidgoyal.kitty", "io.alacritty", "com.github.wez.wezterm", "dev.warp.Warp-Stable",
    ]

    /// Off the main thread: runs `tmux` a few times.
    static func read(frontmostBundleID: String?) -> String? {
        guard let id = frontmostBundleID, terminalBundleIDs.contains(id),
              let tmux = executable(),
              let clients = run(tmux, ["list-clients", "-F", "#{client_activity} #{client_tty}"]),
              let tty = mostRecentClient(clients, now: Int(Date().timeIntervalSince1970)),
              let info = run(tmux, ["display", "-p", "-c", tty,
                                    "#{pane_id} #{pane_in_mode} #{selection_present}"]),
              let pane = paneWithSelection(info)
        else { return nil }

        let clipboard = run(tmux, ["show", "-sv", "set-clipboard"])?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "external"
        let restored = clipboard.isEmpty ? "external" : clipboard
        let listBuffers = ["list-buffers", "-F", "#{buffer_name}"]
        guard let before = run(tmux, listBuffers) else { return nil }

        // One tmux command sequence, so the setting is back before anything else runs.
        let copied = run(tmux, ["set", "-s", "set-clipboard", "off", ";",
                                "send-keys", "-t", pane, "-X", "copy-selection-no-clear", ";",
                                "set", "-s", "set-clipboard", restored])
        // A failed command ends the sequence there, so the setting has to be put back by itself.
        if copied == nil { _ = run(tmux, ["set", "-s", "set-clipboard", restored]) }

        // An older tmux accepts a copy command it doesn't know and does nothing. The newest
        // buffer would then be something copied earlier: not ours to read, or to delete.
        guard let after = run(tmux, listBuffers),
              let buffer = newBuffer(before: before, after: after) else { return nil }
        let text = run(tmux, ["show-buffer", "-b", buffer])
        _ = run(tmux, ["delete-buffer", "-b", buffer])
        return text?.isEmpty == false ? text : nil
    }

    // MARK: - Pure parts

    /// A selection older than this is a leftover, not what you just selected.
    static let maxAge = 120

    /// `list-clients` lines are "activity tty"; the one used last is the one you are looking at —
    /// if it was used in the last `maxAge` seconds. A terminal window without tmux doesn't touch
    /// tmux, so an old tmux selection in another window is not mistaken for this one's.
    static func mostRecentClient(_ output: String, now: Int) -> String? {
        guard let (activity, tty) = output.split(separator: "\n")
            .compactMap({ line -> (Int, String)? in
                let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
                guard parts.count == 2, let activity = Int(parts[0]) else { return nil }
                return (activity, parts[1])
            })
            .max(by: { $0.0 < $1.0 }),
              now - activity <= maxAge
        else { return nil }
        return tty
    }

    /// "%3 1 1" → "%3": the pane, when it is in copy mode and has a selection.
    static func paneWithSelection(_ output: String) -> String? {
        let parts = output.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
        guard parts.count == 3, parts[1] == "1", parts[2] == "1" else { return nil }
        return String(parts[0])
    }

    /// The buffer in `after` that wasn't in `before`: `list-buffers` names, one a line.
    static func newBuffer(before: String, after: String) -> String? {
        let old = Set(before.split(separator: "\n"))
        return after.split(separator: "\n").first { !old.contains($0) }.map(String.init)
    }

    // MARK: - Running tmux

    private static func executable() -> String? {
        ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func run(_ tmux: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmux)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
