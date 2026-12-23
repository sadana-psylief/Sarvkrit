import XCTest
@testable import Sarvkrit

/// Drives the *shipped* script — the exact bytes inside the app bundle — rather than a copy in
/// the source tree, so a build that mangles it fails here. `SARVKRIT_UPDATE_URL` and
/// `SARVKRIT_UPDATE_DIR` exist for this: curl handles `file://`, so the whole thing runs against
/// a fixture and a temp directory with no network involved.
///
/// Shelling out in a test has precedent here — `SleepDisableFlag` does the same with `pmset`.
final class UpdateScriptTests: XCTestCase {
    private var directory: URL!
    private var script: URL!
    private var fixture: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(Bundle.main.bundleIdentifier == AppIdentity.bundleID,
                          "not hosted in Sarvkrit.app — the shipped script isn't reachable")
        script = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources")
            .appendingPathComponent(UpdateCheckAgent.scriptName)
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: script.path),
                          "the shipped script is missing or not executable")
        fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/github-latest-release.json")
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("sarvkrit-script-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        try super.tearDownWithError()
    }

    @discardableResult
    private func runScript(url: URL? = nil, force: Bool = false) throws -> Int32 {
        let process = Process()
        process.executableURL = script
        process.arguments = force ? ["--force"] : []
        process.environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": NSHomeDirectory(),
            "SARVKRIT_UPDATE_DIR": directory.path,
            "SARVKRIT_UPDATE_URL": (url ?? fixture).absoluteString,
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    private var feed: URL { directory.appendingPathComponent(UpdateFeedStore.feedFileName) }
    private var marker: URL { directory.appendingPathComponent(UpdateFeedStore.failureMarkerName) }
    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    private func mtime(_ url: URL) throws -> Date {
        try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
    }

    func testWritesAFeedTheStoreCanRead() throws {
        XCTAssertEqual(try runScript(), 0)
        let snapshot = try XCTUnwrap(UpdateFeedStore(directory: directory).read())
        XCTAssertEqual(snapshot.release.tagName, "v1.0")
    }

    /// launchd fires the job every six hours; the throttle is what makes it fetch once a day.
    func testASecondRunInsideTheWindowDoesNothing() throws {
        try runScript()
        let before = try mtime(feed)
        try runScript()
        XCTAssertEqual(try mtime(feed), before)
    }

    /// "Check Now" would be a no-op most of the time without this.
    func testForceBeatsTheThrottle() throws {
        try runScript()
        let before = try mtime(feed)
        Thread.sleep(forTimeInterval: 1.1)
        try runScript(force: true)
        XCTAssertNotEqual(try mtime(feed), before)
    }

    /// A stale-but-real answer beats no answer, and an empty file would make every later read log
    /// a decode failure forever.
    func testAFailedFetchKeepsTheLastGoodAnswer() throws {
        try runScript()
        let good = try Data(contentsOf: feed)
        XCTAssertEqual(try runScript(url: URL(fileURLWithPath: "/nonexistent/nothing.json"), force: true), 0)
        XCTAssertEqual(try Data(contentsOf: feed), good)
        XCTAssertTrue(exists(marker), "a failed check must leave the marker the app reads")
    }

    /// A captive portal's login page is a successful HTTP response full of HTML.
    func testANonJSONResponseIsRejected() throws {
        try runScript()
        let good = try Data(contentsOf: feed)
        let html = directory.appendingPathComponent("portal.html")
        try Data("<html>sign in</html>".utf8).write(to: html)
        XCTAssertEqual(try runScript(url: html, force: true), 0)
        XCTAssertEqual(try Data(contentsOf: feed), good)
        XCTAssertTrue(exists(marker))
    }

    /// A non-zero exit makes launchd back the job off and eventually stop firing it. The script's
    /// own throttle is the retry policy, so every failure has to look like success to launchd.
    func testFailureStillExitsZero() throws {
        XCTAssertEqual(try runScript(url: URL(fileURLWithPath: "/nonexistent/nothing.json")), 0)
        XCTAssertFalse(exists(feed))
    }

    func testASucceedingRunClearsTheFailureMarker() throws {
        try runScript(url: URL(fileURLWithPath: "/nonexistent/nothing.json"))
        XCTAssertTrue(exists(marker))
        try runScript(force: true)
        XCTAssertFalse(exists(marker))
    }

    /// The write is a rename inside the destination directory so a reader can never see a partial
    /// file. A leftover temp would mean that isn't happening the way it should.
    func testNoTemporaryFilesAreLeftBehind() throws {
        try runScript()
        try runScript(url: URL(fileURLWithPath: "/nonexistent/nothing.json"), force: true)
        let leftovers = try FileManager.default
            .contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix(".latest-release") }
        XCTAssertEqual(leftovers, [])
    }

    // MARK: - The anonymous count

    /// Runs the script with a stand-in for curl that writes down what it was asked to send. Each
    /// line is one request: its body (or "-") and its address.
    private func requests(siteAnswers: Bool = true, force: Bool = true) throws -> [String] {
        let bin = directory.appendingPathComponent("bin")
        let journal = directory.appendingPathComponent("requests")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: journal)
        let curl = bin.appendingPathComponent("curl")
        try """
            #!/bin/sh
            body=-
            while [ $# -gt 0 ]; do
              case "$1" in
                --data-raw) body="$2"; shift ;;
                -o) out="$2"; shift ;;
                http*) url="$1" ;;
              esac
              shift
            done
            echo "$body $url" >> '\(journal.path)'
            [ "$url" = "https://site.test/" ] && [ "\(siteAnswers)" = false ] && exit 22
            cp '\(fixture.path)' "$out"
            """.write(to: curl, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: curl.path)

        let process = Process()
        process.executableURL = script
        process.arguments = force ? ["--force"] : []
        process.environment = [
            "PATH": "\(bin.path):/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": directory.path,
            "SARVKRIT_UPDATE_DIR": directory.path,
            "SARVKRIT_UPDATE_URL": "https://site.test/",
            "SARVKRIT_UPDATE_FALLBACK_URL": "https://github.test/",
        ]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let text = (try? String(contentsOf: journal, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    private var countFile: URL { directory.appendingPathComponent(UsageCount.fileName) }
    private var dayFile: URL { directory.appendingPathComponent("usage-count-day") }
    private let fields = "version=1.4.0&macos=27.2&chip=intel"
    private var today: String {
        Date().formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
    }

    func testWithoutPermissionTheCheckSaysNothing() throws {
        XCTAssertEqual(try requests(), ["- https://site.test/"])
        XCTAssertFalse(exists(dayFile))
    }

    func testTheCountGoesAlongInTheSameRequest() throws {
        try fields.write(to: countFile, atomically: true, encoding: .utf8)
        XCTAssertEqual(try requests(), ["\(fields)&first_this_month=yes https://site.test/"])
        XCTAssertEqual(try UpdateFeedStore(directory: directory).read()?.release.tagName, "v1.0")
    }

    func testOnceADayEvenWithCheckNow() throws {
        try fields.write(to: countFile, atomically: true, encoding: .utf8)
        _ = try requests()
        XCTAssertEqual(try requests(), ["- https://site.test/"])
    }

    func testOnlyTheFirstCountOfAMonthSaysSo() throws {
        try fields.write(to: countFile, atomically: true, encoding: .utf8)
        try "2020-01-01".write(to: dayFile, atomically: true, encoding: .utf8)
        XCTAssertEqual(try requests(), ["\(fields)&first_this_month=yes https://site.test/"])
        // Another day this month. "00" is never today.
        try "\(today.prefix(7))-00".write(to: dayFile, atomically: true, encoding: .utf8)
        XCTAssertEqual(try requests(), ["\(fields)&first_this_month=no https://site.test/"])
    }

    /// launchd runs the script whether or not anyone opens the app.
    func testAMacWhereSarvkritIsNotOpenedIsNotCounted() throws {
        try fields.write(to: countFile, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-60 * 60 * 25)],
            ofItemAtPath: countFile.path)
        XCTAssertEqual(try requests(), ["- https://site.test/"])
    }

    func testGitHubIsAskedOnlyWhenTheSiteFailsAndIsToldNothing() throws {
        try fields.write(to: countFile, atomically: true, encoding: .utf8)
        XCTAssertEqual(try requests(siteAnswers: false), [
            "\(fields)&first_this_month=yes https://site.test/",
            "- https://github.test/",
        ])
        XCTAssertFalse(exists(dayFile), "not counted, so it is tried again")
        XCTAssertTrue(exists(feed), "the update check still worked")
    }

    func testTheThrottleHoldsForTheCountToo() throws {
        _ = try requests()
        try fields.write(to: countFile, atomically: true, encoding: .utf8)
        XCTAssertEqual(try requests(force: false), [])
    }
}
