import XCTest
@testable import Sarvkrit

/// The enable script runs as **root**, and the watchdog it starts is what restores normal sleep
/// after a crash. "Looks about right" isn't good enough for a root shell command, so its shape is
/// asserted directly. `SleepWatchdogRunTests` runs it.
final class SleepDisableFlagTests: XCTestCase {

    private func enableScript(
        pid: Int32 = 4242, deadline: Date = Date(timeIntervalSince1970: 1_800_000_000)
    ) -> String {
        SleepDisableFlag.enableScript(pid: pid, deadline: deadline)
    }

    /// The launchd job the script would bootstrap, parsed the way launchd parses it.
    private func job(_ script: String) throws -> [String: Any] {
        try SleepWatchdogRunTests.job(in: script)
    }

    private func watchdog(_ script: String) throws -> String {
        try XCTUnwrap((job(script)["ProgramArguments"] as? [String])?.last)
    }

    func testTheScriptSetsTheFlag() {
        XCTAssertTrue(enableScript().contains("pmset -a disablesleep 1"))
    }

    func testTheWatchdogWatchesOurActualProcess() throws {
        // If it watched the wrong PID it would either never clean up, or clean up immediately.
        XCTAssertTrue(try watchdog(enableScript(pid: 9_876)).contains("kill -0 9876"))
    }

    func testTheWatchdogClearsTheFlagWhenItFinishes() throws {
        // The whole point: after a crash this line is what gives the Mac its sleep back.
        XCTAssertTrue(try watchdog(enableScript()).hasSuffix("/usr/bin/pmset -a disablesleep 0"))
    }

    func testTheWatchdogHonoursTheDeadlineOnTheClock() throws {
        let script = try watchdog(enableScript(deadline: Date(timeIntervalSince1970: 1_800_000_123.9)))
        XCTAssertTrue(script.contains("[ \"$(/bin/date +%s)\" -lt 1800000123 ]"), script)
    }

    func testAPendingWatchdogIsReplacedRatherThanStacked() throws {
        for script in [enableScript(), SleepDisableFlag.disableScript()] {
            XCTAssertTrue(script.contains("/bin/launchctl bootout system/\(SleepDisableFlag.jobLabel)"))
            XCTAssertTrue(script.contains("pkill -f '\(SleepDisableFlag.watchdogTag)'"))
        }
        XCTAssertTrue(try watchdog(enableScript()).contains(SleepDisableFlag.watchdogTag))
    }

    /// What `do shell script ... with administrator privileges` leaves running is killed when it
    /// returns, `nohup` or not. This test used to insist on `nohup`.
    func testTheWatchdogIsALaunchdJobRatherThanBackgrounded() throws {
        let script = enableScript()
        XCTAssertTrue(script.contains("/bin/launchctl bootstrap system \"$STAGE/job.plist\""))
        XCTAssertFalse(script.contains("nohup"))
        XCTAssertFalse(script.contains(" &\n") || script.hasSuffix("&"), "nothing is backgrounded")

        let job = try job(script)
        XCTAssertEqual(job["Label"] as? String, SleepDisableFlag.jobLabel)
        XCTAssertNotEqual(SleepDisableFlag.jobLabel, FanHelperScript.jobLabel)
        XCTAssertEqual(job["RunAtLoad"] as? Bool, true)
        XCTAssertEqual(job["KeepAlive"] as? Bool, false)
    }

    func testTheFlagIsSetBeforeTheWatchdogStarts() throws {
        // The other way round, a watchdog that found the app gone would clear the flag first and
        // then have it set behind its back.
        let script = enableScript()
        let set = try XCTUnwrap(script.range(of: "pmset -a disablesleep 1"))
        let start = try XCTUnwrap(script.range(of: "launchctl bootstrap"))
        XCTAssertLessThan(set.lowerBound, start.lowerBound)
    }

    func testThePlistIsRootOwnedAndOutOfReach() {
        let script = enableScript()
        XCTAssertTrue(script.contains("/usr/bin/mktemp -d /var/run/sarvkrit-sleep.XXXXXXXX"))
        XCTAssertTrue(script.contains("/usr/sbin/chown root:wheel \"$STAGE\""))
        XCTAssertTrue(script.contains("/bin/chmod 0700 \"$STAGE\""))
    }

    func testTheDisableScriptReportsWhetherSleepCameBack() {
        // Booting out a job that has already gone fails. Were that last, a successful restore
        // would be reported as a refusal.
        XCTAssertTrue(SleepDisableFlag.disableScript().hasSuffix("/usr/bin/pmset -a disablesleep 0"))
    }

    func testEveryBinaryIsCalledByAbsolutePath() {
        // A root shell shouldn't be resolving commands through an inherited PATH.
        for script in [enableScript(), SleepDisableFlag.disableScript()] {
            for tool in ["pmset", "launchctl", "pkill", "mktemp", "chown", "chmod", "cat", "rm",
                         "sleep", "date"] {
                XCTAssertNil(script.range(of: "(^|[ (;])\(tool) ", options: .regularExpression),
                             "\(tool) is called without a full path")
            }
        }
    }
}

/// Runs the generated scripts, with everything that would touch this Mac swapped for a stand-in.
/// No password, no root, no real `pmset` and no real `launchctl`.
final class SleepWatchdogRunTests: XCTestCase {
    private var folder: URL!
    private var log: URL { folder.appendingPathComponent("log") }
    private var started: [Process] = []

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("sleep-watchdog-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try stub("pmset", "echo \"pmset $*\" >> '\(log.path)'")
        try stub("launchctl", "echo \"launchctl $1\" >> '\(log.path)'")
    }

    override func tearDown() {
        for process in started where process.isRunning { process.terminate() }
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    // MARK: - The watchdog

    func testQuittingBringsSleepBack() throws {
        let app = try run("/bin/sleep", ["60"])
        let watchdog = try startWatchdog(watching: app, deadline: Date().addingTimeInterval(60))
        assertStillWaiting(watchdog)

        app.terminate()
        app.waitUntilExit()

        try assertRestoresSleep(watchdog)
    }

    func testCrashingBringsSleepBack() throws {
        let app = try run("/bin/sleep", ["60"])
        let watchdog = try startWatchdog(watching: app, deadline: Date().addingTimeInterval(60))
        assertStillWaiting(watchdog)

        kill(app.processIdentifier, SIGKILL)
        app.waitUntilExit()

        try assertRestoresSleep(watchdog)
    }

    func testTheTimerRunningOutBringsSleepBackWithTheAppStillOpen() throws {
        let app = try run("/bin/sleep", ["60"])
        let watchdog = try startWatchdog(watching: app, deadline: Date().addingTimeInterval(3))
        assertStillWaiting(watchdog)

        try assertRestoresSleep(watchdog)
        XCTAssertTrue(app.isRunning, "it was the deadline that ended it, not the app going away")
    }

    // MARK: - The scripts around it

    func testEnablingReplacesTheOldJobThenSetsTheFlagThenStartsTheNew() throws {
        XCTAssertEqual(try runScript(enableScript()), 0)
        XCTAssertEqual(try logged(), [
            "launchctl bootout", "pmset -a disablesleep 1", "launchctl bootstrap"])
    }

    func testAJobStillLeavingIsRetried() throws {
        // Booting a job out returns before it has quite gone, and until then the label is taken.
        try stub("launchctl", """
            echo "launchctl $1" >> '\(log.path)'
            [ "$1" = bootstrap ] || exit 0
            [ $(grep -c bootstrap '\(log.path)') -ge 3 ]
            """)
        XCTAssertEqual(try runScript(enableScript()), 0)
        XCTAssertEqual(try logged().filter { $0 == "launchctl bootstrap" }.count, 3)
        XCTAssertFalse(try logged().contains("pmset -a disablesleep 0"))
    }

    func testAWatchdogThatWillNotStartLeavesSleepOn() throws {
        try stub("launchctl", "echo \"launchctl $1\" >> '\(log.path)'; exit 5")
        XCTAssertNotEqual(try runScript(enableScript()), 0)
        XCTAssertEqual(try logged().last, "pmset -a disablesleep 0",
                       "nothing would be left to restore sleep, so it must not stay off")
        XCTAssertEqual(try stagesLeft(), [])
    }

    func testAFailureBeforeTheJobIsWrittenLeavesSleepOnToo() throws {
        let script = enableScript().replacingOccurrences(of: "/usr/bin/mktemp", with: "/usr/bin/false")
        XCTAssertNotEqual(try runScript(script), 0)
        XCTAssertEqual(try logged().last, "pmset -a disablesleep 0")
        XCTAssertFalse(try logged().contains("launchctl bootstrap"))
    }

    func testDisablingSucceedsWhenTheWatchdogHasAlreadyGone() throws {
        try stub("launchctl", "exit 113")
        XCTAssertEqual(try runScript(SleepDisableFlag.disableScript()), 0)
        XCTAssertEqual(try logged(), ["pmset -a disablesleep 0"])
    }

    // MARK: - Helpers

    static func job(in script: String) throws -> [String: Any] {
        let start = try XCTUnwrap(script.range(of: "<?xml"))
        let plist = script[start.lowerBound...].components(separatedBy: "\nPLIST")[0]
        return try XCTUnwrap(PropertyListSerialization.propertyList(
            from: Data(plist.utf8), format: nil) as? [String: Any])
    }

    private func enableScript(pid: Int32 = 4242) -> String {
        SleepDisableFlag.enableScript(pid: pid, deadline: Date().addingTimeInterval(60))
    }

    private func stub(_ name: String, _ body: String) throws {
        let url = folder.appendingPathComponent(name)
        try "#!/bin/sh\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    /// Points the script at the stand-ins. `pkill` and `chown` go too: one would reach the
    /// watchdogs of other tests, the other needs root.
    private func harmless(_ script: String) -> String {
        script
            .replacingOccurrences(of: "/usr/bin/pmset", with: folder.appendingPathComponent("pmset").path)
            .replacingOccurrences(of: "/bin/launchctl", with: folder.appendingPathComponent("launchctl").path)
            .replacingOccurrences(of: "/usr/bin/pkill", with: "/usr/bin/true")
            .replacingOccurrences(of: "/usr/sbin/chown", with: "/usr/bin/true")
            .replacingOccurrences(of: "/var/run/", with: folder.path + "/")
            .replacingOccurrences(of: "/bin/sleep 5", with: "/bin/sleep 0.2")
            .replacingOccurrences(of: "/bin/sleep 1\n", with: "/bin/sleep 0.1\n")
    }

    private func run(_ path: String, _ arguments: [String]) throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        started.append(process)
        return process
    }

    private func runScript(_ script: String) throws -> Int32 {
        let process = try run("/bin/sh", ["-c", harmless(script)])
        process.waitUntilExit()
        return process.terminationStatus
    }

    /// The command launchd would run, taken back out of the plist in the enable script.
    private func startWatchdog(watching app: Process, deadline: Date) throws -> Process {
        let script = SleepDisableFlag.enableScript(pid: app.processIdentifier, deadline: deadline)
        let command = try XCTUnwrap(Self.job(in: script)["ProgramArguments"] as? [String])
        return try run(command[0], command.dropFirst().map(harmless))
    }

    private func assertStillWaiting(_ watchdog: Process, line: UInt = #line) {
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertTrue(watchdog.isRunning, "it gave up early", line: line)
        XCTAssertEqual(try logged(), [], line: line)
    }

    private func assertRestoresSleep(_ watchdog: Process, line: UInt = #line) throws {
        let limit = Date().addingTimeInterval(15)
        while watchdog.isRunning, Date() < limit { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertFalse(watchdog.isRunning, "it never finished", line: line)
        XCTAssertEqual(try logged(), ["pmset -a disablesleep 0"], line: line)
    }

    private func logged() throws -> [String] {
        guard FileManager.default.fileExists(atPath: log.path) else { return [] }
        return try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init)
    }

    private func stagesLeft() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix("sarvkrit-sleep") }
    }
}
