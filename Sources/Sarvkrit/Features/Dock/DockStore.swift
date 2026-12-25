import Foundation
import os

/// Profiles on disk. The directory is injectable so a test never touches the real one.
///
/// A file that will not decode is left exactly as it was. The dock shows empty for the session
/// rather than replacing someone's layout with the starter profile.
final class DockStore: ObservableObject {
    private let log = Logger(subsystem: AppIdentity.logSubsystem, category: "DockStore")
    private let directory: URL
    private let fileURL: URL
    private var preserveCorrupt = false
    private var needsMaterialize = false

    @Published private(set) var document: DockDocument

    init(directory: URL? = nil) {
        let base = directory ?? Self.defaultDirectory
        self.directory = base
        self.fileURL = base.appendingPathComponent("profiles.json")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(
            at: base.appendingPathComponent("wallpapers", isDirectory: true),
            withIntermediateDirectories: true
        )
        try? FileManager.default.createDirectory(
            at: base.appendingPathComponent("memos", isDirectory: true),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: fileURL.path) {
            document = Self.load(from: fileURL, log: log, preserve: &preserveCorrupt)
        } else {
            document = .starter()
            needsMaterialize = true
        }
    }

    static var defaultDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("Sarvkrit", isDirectory: true)
            .appendingPathComponent("Dock", isDirectory: true)
    }

    var wallpaperDirectory: URL { directory.appendingPathComponent("wallpapers", isDirectory: true) }
    var memoDirectory: URL { directory.appendingPathComponent("memos", isDirectory: true) }
    var quickNoteURL: URL { directory.appendingPathComponent("quick-note.txt") }
    var currencyCacheURL: URL { directory.appendingPathComponent("currency.json") }

    /// Writes the starter the first time the feature is switched on. A corrupt file is never
    /// replaced, and a file that already exists is left alone.
    func materialize() {
        guard needsMaterialize, !preserveCorrupt else { return }
        save()
        needsMaterialize = false
    }

    func mutate(_ body: (inout DockDocument) -> Void) {
        var next = document
        body(&next)
        if next.profiles.isEmpty { next = .empty() }
        if !next.profiles.contains(where: { $0.id == next.activeProfileID }) {
            next.activeProfileID = next.profiles[0].id
        }
        document = next
        save()
    }

    func updateActive(_ body: (inout DockProfile) -> Void) {
        mutate { document in
            guard let index = document.profiles.firstIndex(where: { $0.id == document.activeProfileID }) else { return }
            body(&document.profiles[index])
        }
    }

    private func save() {
        guard !preserveCorrupt else { return }
        do {
            let data = try JSONEncoder().encode(document)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            log.error("profiles.json could not be written: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func load(from url: URL, log: Logger, preserve: inout Bool) -> DockDocument {
        guard let data = try? Data(contentsOf: url) else {
            preserve = true
            return .empty()
        }
        do {
            return try JSONDecoder().decode(DockDocument.self, from: data)
        } catch {
            log.error("profiles.json could not be decoded: \(error.localizedDescription, privacy: .public)")
            preserve = true
            return .empty()
        }
    }
}
