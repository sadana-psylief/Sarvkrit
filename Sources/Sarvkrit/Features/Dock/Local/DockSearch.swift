import Foundation

enum DockSearch {
    static func hits(matching query: String, scope: String) -> [DockSearchHit] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return [] }
        var hits: [DockSearchHit] = []
        if scope != "files" { hits.append(contentsOf: apps(matching: needle)) }
        if scope != "apps" { hits.append(contentsOf: files(matching: needle)) }
        return Array(hits.prefix(8))
    }

    private static func apps(matching needle: String) -> [DockSearchHit] {
        let roots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
        ]
        var hits: [DockSearchHit] = []
        for root in roots {
            let urls = (try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            )) ?? []
            for url in urls where url.pathExtension == "app" {
                let name = url.deletingPathExtension().lastPathComponent
                if name.lowercased().contains(needle) {
                    hits.append(DockSearchHit(path: url.path, title: name))
                }
            }
        }
        return hits
    }

    private static func files(matching needle: String) -> [DockSearchHit] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = ["Desktop", "Documents", "Downloads"].map { home.appendingPathComponent($0) }
        var hits: [DockSearchHit] = []
        for root in roots {
            guard let enumerator = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            var seen = 0
            for case let url as URL in enumerator {
                seen += 1
                if seen > 400 { break }
                let name = url.lastPathComponent
                if name.lowercased().contains(needle) {
                    hits.append(DockSearchHit(path: url.path, title: name))
                }
                if hits.count >= 8 { break }
            }
        }
        return hits
    }
}

/// Spotlight, for the search plate. The directory scan in `hits` is the immediate answer; this
/// replaces it when the metadata query gathers, which is what reaches apps and files the scan
/// would have capped.
final class DockMetadataSearch: NSObject {
    private var query: NSMetadataQuery?
    private var handler: (([DockSearchHit]) -> Void)?

    func run(matching text: String, scope: String, done: @escaping ([DockSearchHit]) -> Void) {
        stop()
        let needle = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return }
        let query = NSMetadataQuery()
        self.query = query
        handler = done
        query.searchScopes = Self.scopes(scope)
        if scope == "apps" {
            query.predicate = NSPredicate(
                format: "kMDItemDisplayName CONTAINS[cd] %@ AND kMDItemContentTypeTree == 'com.apple.application-bundle'",
                needle
            )
        } else {
            query.predicate = NSPredicate(format: "kMDItemDisplayName CONTAINS[cd] %@", needle)
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(gathered(_:)),
            name: .NSMetadataQueryDidFinishGathering,
            object: query
        )
        if !query.start() { stop() }
    }

    private func stop() {
        query?.stop()
        if let query {
            NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidFinishGathering, object: query)
        }
        query = nil
        handler = nil
    }

    @objc private func gathered(_ note: Notification) {
        guard let query = note.object as? NSMetadataQuery else { return }
        query.disableUpdates()
        var hits: [DockSearchHit] = []
        for index in 0..<min(query.resultCount, 8) {
            guard let item = query.result(at: index) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String
            else { continue }
            let title = (item.value(forAttribute: NSMetadataItemDisplayNameKey) as? String)
                ?? URL(fileURLWithPath: path).lastPathComponent
            hits.append(DockSearchHit(path: path, title: title))
        }
        let deliver = handler
        stop()
        deliver?(hits)
    }

    private static func scopes(_ scope: String) -> [Any] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let apps: [Any] = [
            "/Applications",
            "/System/Applications",
            home.appendingPathComponent("Applications").path,
        ]
        let files: [Any] = ["Desktop", "Documents", "Downloads"].map { home.appendingPathComponent($0).path }
        switch scope {
        case "apps": return apps
        case "files": return files
        default: return apps + files
        }
    }
}
