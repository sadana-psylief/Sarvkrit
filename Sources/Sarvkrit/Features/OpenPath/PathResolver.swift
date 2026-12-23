import Foundation

/// What the resolver needs from the disk, so its rules can be tested without one.
protocol PathLookup {
    /// nil when nothing is there; otherwise whether it is a folder.
    func isDirectory(atPath path: String) -> Bool?
    /// Items named `name` (any case) somewhere inside `roots`.
    func find(named name: String, in roots: [String]) -> [String]
}

/// Finds the file or folder a piece of selected text is talking about. Pure apart from
/// `PathLookup`, so every rule is a test case.
///
/// Built for paths an AI wrote: they are often partial (`Features/AI/Core`), relative to a
/// project you never named, wrapped in backticks, or carry a line number (`AIClient.swift:42`).
/// So the text is cleaned, each path-looking piece is tried as a full path, then inside each
/// known location, and finally by its ending anywhere in the known locations.
enum PathResolver {

    struct Found: Equatable {
        let path: String
        let isDirectory: Bool
    }

    static let maxResults = 12

    static func resolve(_ selection: String, roots: [String], home: String,
                        lookup: PathLookup) -> [Found] {
        let roots = roots.map { expand($0, home: home) }
        var results: [Found] = []
        for candidate in candidates(in: selection) {
            results += matches(for: candidate, roots: roots, home: home, lookup: lookup)
            if !results.isEmpty { break }   // the first piece that leads somewhere wins
        }
        var seen = Set<String>()
        return Array(results.filter { seen.insert($0.path).inserted }.prefix(maxResults))
    }

    // MARK: - Finding the path in the text

    /// The whole selection first (paths can contain spaces), then each word that looks like a
    /// path, cleaned.
    static func candidates(in selection: String) -> [String] {
        let text = String(selection.prefix(4_000)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        var result: [String] = []
        let whole = clean(text)
        if !whole.contains("\n"), looksLikePath(whole) { result.append(whole) }
        for word in text.components(separatedBy: .whitespacesAndNewlines) {
            let cleaned = clean(word)
            if looksLikePath(cleaned), !result.contains(cleaned) { result.append(cleaned) }
        }
        return result
    }

    /// Quotes, backticks and brackets around it, punctuation after it, `file://`, `./`, and a
    /// `:line` or `:line:column` ending all go.
    static func clean(_ raw: String) -> String {
        let wrappers = CharacterSet(charactersIn: "`'\"“”‘’()[]{}<>")
        var text = raw.trimmingCharacters(in: wrappers.union(.whitespacesAndNewlines))
        // Only at the end: a leading dot is part of `./x` and `.gitignore`.
        while let last = text.unicodeScalars.last,
              CharacterSet(charactersIn: ".,;:!?").union(wrappers).contains(last) {
            text.removeLast()
        }
        if text.lowercased().hasPrefix("file://") {
            text = URL(string: text)?.path ?? String(text.dropFirst(7))
        }
        if let range = text.range(of: #":\d+(:\d+)?$"#, options: .regularExpression) {
            text.removeSubrange(range)
        }
        while text.hasPrefix("./") { text.removeFirst(2) }
        return text
    }

    /// Has a slash or a tilde, or is a file name with an extension. Web addresses are not paths.
    static func looksLikePath(_ text: String) -> Bool {
        guard !text.isEmpty, !text.contains("://"), !text.hasPrefix("www.") else { return false }
        if text.hasPrefix("~") || text.contains("/") { return text.count > 1 }
        return text.range(of: #"^[\w.@+-]+\.[A-Za-z][A-Za-z0-9]{0,7}$"#, options: .regularExpression) != nil
    }

    // MARK: - Finding it on disk

    private static func matches(for candidate: String, roots: [String], home: String,
                                lookup: PathLookup) -> [Found] {
        let isAbsolute = candidate.hasPrefix("/") || candidate.hasPrefix("~")
        if isAbsolute {
            let path = expand(candidate, home: home)
            if let isDirectory = lookup.isDirectory(atPath: path) {
                return [Found(path: path, isDirectory: isDirectory)]
            }
        } else {
            let direct = roots.compactMap { root -> Found? in
                let path = (root as NSString).appendingPathComponent(candidate)
                return lookup.isDirectory(atPath: path).map { Found(path: path, isDirectory: $0) }
            }
            if !direct.isEmpty { return direct }
        }
        return byEnding(candidate, roots: roots, lookup: lookup)
    }

    /// `…/Sources/A/B.swift` that doesn't exist as written: look for items named `B.swift`, keep
    /// the ones ending in the longest part of the path that matches anything.
    private static func byEnding(_ candidate: String, roots: [String], lookup: PathLookup) -> [Found] {
        let parts = candidate.split(separator: "/").map(String.init).filter { $0 != "~" && !$0.isEmpty }
        guard let name = parts.last else { return [] }
        let found = lookup.find(named: name, in: roots)
        guard !found.isEmpty else { return [] }
        for length in stride(from: parts.count, through: 1, by: -1) {
            let ending = "/" + parts.suffix(length).joined(separator: "/")
            let hits = found.filter { $0.lowercased().hasSuffix(ending.lowercased()) }
            if !hits.isEmpty {
                return rank(hits).compactMap { path in
                    lookup.isDirectory(atPath: path).map { Found(path: path, isDirectory: $0) }
                }
            }
        }
        return []
    }

    /// Real sources before build output and dependencies, then shorter paths first.
    static func rank(_ paths: [String]) -> [String] {
        let noisy = ["/build/", "/DerivedData/", "/.build/", "/node_modules/", "/.git/", "/Pods/",
                     "/.Trash/", "/Library/Caches/"]
        func isNoisy(_ path: String) -> Bool { noisy.contains { path.contains($0) } }
        return paths.sorted { lhs, rhs in
            if isNoisy(lhs) != isNoisy(rhs) { return !isNoisy(lhs) }
            if lhs.count != rhs.count { return lhs.count < rhs.count }
            return lhs < rhs
        }
    }

    static func expand(_ path: String, home: String) -> String {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home + path.dropFirst(1) }
        return path
    }

    // MARK: - Opening

    /// Anything that would *run*, install or jump somewhere when opened goes to Finder instead
    /// of its default app: programs (by extension or by the execute permission, so a script
    /// with no extension counts), installers, location files, and bundles that launch.
    static func shouldRevealInsteadOfOpening(_ path: String, isDirectory: Bool,
                                             isExecutable: Bool = false) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        if isDirectory {
            // A plain folder has the execute permission too (it means "can enter"), so folders
            // go by extension only: these are bundles that launch, install or run.
            let launching: Set<String> = ["app", "workflow", "action", "prefpane", "saver",
                                          "scptd", "pkg", "mpkg", "qlgenerator", "kext",
                                          "plugin", "bundle", "appex", "mdimporter", "wdgt"]
            return launching.contains(ext)
        }
        if isExecutable { return true }
        let risky: Set<String> = ["app", "command", "tool", "sh", "zsh", "bash", "fish", "csh",
                                  "ksh", "workflow", "scpt", "applescript", "terminal", "pkg",
                                  "mpkg", "action", "jar", "py", "rb", "pl", "php", "js",
                                  "fileloc", "inetloc", "webloc", "url", "dmg", "iso",
                                  "mobileconfig", "configprofile", "shortcut", "osax"]
        return risky.contains(ext)
    }

    /// The same rule, asked of the real disk. A symbolic link or a Finder alias opens what it
    /// points to, so its target is judged as well as its own name — otherwise `notes.txt`
    /// pointing at an app would launch it. One that leads nowhere is only shown.
    static func shouldRevealOnDisk(_ path: String) -> Bool {
        guard let target = target(of: URL(fileURLWithPath: path)) else { return true }
        return [path, target.path].contains { candidate in
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: candidate, isDirectory: &isDirectory)
            else { return true }
            let isExecutable = !isDirectory.boolValue
                && FileManager.default.isExecutableFile(atPath: candidate)
            return shouldRevealInsteadOfOpening(candidate, isDirectory: isDirectory.boolValue,
                                                isExecutable: isExecutable)
        }
    }

    /// Where opening `url` ends up: symbolic links and Finder aliases followed, however they are
    /// chained. nil when an alias can't be resolved, or the chain doesn't end.
    static func target(of url: URL) -> URL? {
        var url = url.resolvingSymlinksInPath()
        for _ in 0..<8 {
            guard (try? url.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true
            else { return url }
            guard let next = try? URL(resolvingAliasFileAt: url,
                                      options: [.withoutUI, .withoutMounting])
            else { return nil }
            url = next.resolvingSymlinksInPath()
        }
        return nil
    }
}

/// The real disk: FileManager to check, Spotlight's index (`mdfind`) to search.
struct DiskPathLookup: PathLookup {
    func isDirectory(atPath path: String) -> Bool? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { return nil }
        return isDirectory.boolValue
    }

    func find(named name: String, in roots: [String]) -> [String] {
        let escaped = name.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "*", with: "\\*")
        var results: [String] = []
        for root in roots where isDirectory(atPath: root) == true {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
            process.arguments = ["-onlyin", root, "kMDItemFSName == \"\(escaped)\"c"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { continue }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            results += String(decoding: data, as: UTF8.self)
                .split(separator: "\n").map(String.init).prefix(200)
        }
        return results
    }
}
