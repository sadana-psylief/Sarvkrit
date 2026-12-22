import XCTest
@testable import Sarvkrit

/// A pretend disk: a set of folders and files, and a search by name across them.
private struct FakeDisk: PathLookup {
    var folders: Set<String>
    var files: Set<String>

    func isDirectory(atPath path: String) -> Bool? {
        if folders.contains(path) { return true }
        if files.contains(path) { return false }
        return nil
    }

    func find(named name: String, in roots: [String]) -> [String] {
        (folders.union(files)).filter { path in
            (path as NSString).lastPathComponent.lowercased() == name.lowercased()
                && roots.contains { path.hasPrefix($0 + "/") }
        }.sorted()
    }
}

final class PathResolverTests: XCTestCase {
    private let home = "/Users/me"
    private let roots = ["~/dev", "~/work"]
    private let disk = FakeDisk(
        folders: ["/Users/me/dev", "/Users/me/work", "/Users/me/dev/Sarvkrit",
                  "/Users/me/dev/Sarvkrit/Sources/Sarvkrit/Features/AI/Core",
                  "/Users/me/dev/Sarvkrit/build/Sources/Sarvkrit/Features/AI/Core",
                  "/Users/me/Library/Application Support/Sarvkrit"],
        files: ["/Users/me/dev/Sarvkrit/Sources/Sarvkrit/Features/AI/Core/AIClient.swift",
                "/Users/me/work/app/src/main.ts", "/Users/me/dev/other/src/main.ts",
                "/Users/me/dev/Sarvkrit/.gitignore", "/Users/me/dev/tools/run.command"])

    private func paths(_ text: String) -> [String] {
        PathResolver.resolve(text, roots: roots, home: home, lookup: disk).map(\.path)
    }

    // MARK: Full paths

    func testAFullPathOpensAsItIs() {
        XCTAssertEqual(paths("/Users/me/dev/Sarvkrit"), ["/Users/me/dev/Sarvkrit"])
    }

    func testATildePathIsExpanded() {
        XCTAssertEqual(paths("~/dev/Sarvkrit"), ["/Users/me/dev/Sarvkrit"])
    }

    func testAPathWithSpacesWorksWhenItIsTheWholeSelection() {
        XCTAssertEqual(paths("~/Library/Application Support/Sarvkrit"),
                       ["/Users/me/Library/Application Support/Sarvkrit"])
    }

    // MARK: Partial paths

    func testAPartialPathIsFoundInsideAKnownLocation() {
        XCTAssertEqual(paths("Sarvkrit/Sources/Sarvkrit/Features/AI/Core/AIClient.swift"),
                       ["/Users/me/dev/Sarvkrit/Sources/Sarvkrit/Features/AI/Core/AIClient.swift"])
    }

    func testAPathEndingIsFoundAnywhereInTheKnownLocationsWithSourcesBeforeBuildOutput() {
        XCTAssertEqual(paths("Features/AI/Core"),
                       ["/Users/me/dev/Sarvkrit/Sources/Sarvkrit/Features/AI/Core",
                        "/Users/me/dev/Sarvkrit/build/Sources/Sarvkrit/Features/AI/Core"])
    }

    func testAFileNameAloneIsFound() {
        XCTAssertEqual(paths("AIClient.swift"),
                       ["/Users/me/dev/Sarvkrit/Sources/Sarvkrit/Features/AI/Core/AIClient.swift"])
    }

    func testAWrongStartStillFindsTheRightEnding() {
        XCTAssertEqual(paths("/home/runner/project/Sources/Sarvkrit/Features/AI/Core/AIClient.swift"),
                       ["/Users/me/dev/Sarvkrit/Sources/Sarvkrit/Features/AI/Core/AIClient.swift"])
    }

    func testSeveralMatchesAreAllOfferedShortestFirst() {
        XCTAssertEqual(paths("src/main.ts"), ["/Users/me/work/app/src/main.ts", "/Users/me/dev/other/src/main.ts"])
    }

    // MARK: Messy selections

    func testThePathIsFoundInsideASentence() {
        XCTAssertEqual(paths("I changed `Features/AI/Core/AIClient.swift:42` to fix it."),
                       ["/Users/me/dev/Sarvkrit/Sources/Sarvkrit/Features/AI/Core/AIClient.swift"])
    }

    func testCleaning() {
        XCTAssertEqual(PathResolver.clean("`AIClient.swift:42:7`,"), "AIClient.swift")
        XCTAssertEqual(PathResolver.clean("\"./src/main.ts\""), "src/main.ts")
        XCTAssertEqual(PathResolver.clean("(~/dev/Sarvkrit)."), "~/dev/Sarvkrit")
        XCTAssertEqual(PathResolver.clean("file:///Users/me/dev/a%20b"), "/Users/me/dev/a b")
        XCTAssertEqual(PathResolver.clean(".gitignore"), ".gitignore")
    }

    func testWebAddressesAndPlainWordsAreNotPaths() {
        XCTAssertFalse(PathResolver.looksLikePath("https://github.com/a/b"))
        XCTAssertFalse(PathResolver.looksLikePath("hello"))
        XCTAssertFalse(PathResolver.looksLikePath("/"))
        XCTAssertTrue(PathResolver.looksLikePath("main.ts"))
        XCTAssertTrue(PathResolver.looksLikePath("src/main"))
    }

    func testNothingFoundIsAnEmptyList() {
        XCTAssertEqual(paths("NoSuchFile.swift"), [])
        XCTAssertEqual(paths("just some words"), [])
        XCTAssertEqual(paths(""), [])
    }

    // MARK: Opening

    func testThingsThatWouldRunAreShownInFinderInstead() {
        XCTAssertTrue(PathResolver.shouldRevealInsteadOfOpening("/x/run.command", isDirectory: false))
        XCTAssertTrue(PathResolver.shouldRevealInsteadOfOpening("/x/setup.sh", isDirectory: false))
        XCTAssertTrue(PathResolver.shouldRevealInsteadOfOpening("/Applications/X.app", isDirectory: true))
        XCTAssertFalse(PathResolver.shouldRevealInsteadOfOpening("/x/notes.md", isDirectory: false))
        XCTAssertFalse(PathResolver.shouldRevealInsteadOfOpening("/x/folder", isDirectory: true))
        // A program with no extension is caught by its execute permission.
        XCTAssertTrue(PathResolver.shouldRevealInsteadOfOpening("/x/scripts/deploy", isDirectory: false,
                                                                isExecutable: true))
        XCTAssertFalse(PathResolver.shouldRevealInsteadOfOpening("/x/scripts/deploy", isDirectory: false))
        // Location files jump somewhere; bundles launch.
        for path in ["/x/a.fileloc", "/x/a.inetloc", "/x/a.webloc", "/x/a.dmg", "/x/a.js"] {
            XCTAssertTrue(PathResolver.shouldRevealInsteadOfOpening(path, isDirectory: false), path)
        }
        for path in ["/x/A.workflow", "/x/A.prefPane", "/x/A.saver", "/x/A.scptd", "/x/A.pkg"] {
            XCTAssertTrue(PathResolver.shouldRevealInsteadOfOpening(path, isDirectory: true), path)
        }
        // A folder's execute permission means "can enter", not "runs".
        XCTAssertFalse(PathResolver.shouldRevealInsteadOfOpening("/x/folder", isDirectory: true,
                                                                 isExecutable: true))
    }

    // MARK: Links and aliases

    /// A folder of its own on the real disk, gone when the test ends.
    private func scratchFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PathResolverTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func link(_ name: String, to target: URL, in folder: URL) throws -> String {
        let path = folder.appendingPathComponent(name).path
        try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: target.path)
        return path
    }

    func testALinkIsJudgedByWhatItOpens() throws {
        let folder = try scratchFolder()
        let app = folder.appendingPathComponent("Thing.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        let script = folder.appendingPathComponent("deploy")
        try Data("#!/bin/sh\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let notes = folder.appendingPathComponent("notes.md")
        try Data("hello".utf8).write(to: notes)

        let toApp = try link("readme.txt", to: app, in: folder)
        XCTAssertTrue(PathResolver.shouldRevealOnDisk(toApp))
        XCTAssertTrue(PathResolver.shouldRevealOnDisk(
            try link("again.txt", to: URL(fileURLWithPath: toApp), in: folder)), "a link to a link")
        XCTAssertTrue(PathResolver.shouldRevealOnDisk(try link("log.txt", to: script, in: folder)))
        XCTAssertTrue(PathResolver.shouldRevealOnDisk(
            try link("gone.txt", to: folder.appendingPathComponent("missing"), in: folder)))
        XCTAssertFalse(PathResolver.shouldRevealOnDisk(try link("same.md", to: notes, in: folder)))
        XCTAssertFalse(PathResolver.shouldRevealOnDisk(notes.path))
        XCTAssertFalse(PathResolver.shouldRevealOnDisk(folder.path))
    }

    func testAFinderAliasIsJudgedByWhatItOpens() throws {
        let folder = try scratchFolder()
        let app = folder.appendingPathComponent("Thing.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        let notes = folder.appendingPathComponent("notes.md")
        try Data("hello".utf8).write(to: notes)

        func alias(_ name: String, to target: URL) throws -> String {
            let url = folder.appendingPathComponent(name)
            let bookmark = try target.bookmarkData(options: .suitableForBookmarkFile,
                                                   includingResourceValuesForKeys: nil, relativeTo: nil)
            try URL.writeBookmarkData(bookmark, to: url)
            return url.path
        }

        XCTAssertTrue(PathResolver.shouldRevealOnDisk(try alias("Thing alias", to: app)))
        XCTAssertFalse(PathResolver.shouldRevealOnDisk(try alias("notes alias", to: notes)))
    }

    func testDefaults() {
        XCTAssertEqual(OpenPathStore.defaultShortcut.displayString, "⌃⌥B")
        XCTAssertEqual(OpenPathStore.defaultRoots, ["~/dev", "~/work", "~/Documents", "~/Desktop", "~/Downloads"])
    }
}
