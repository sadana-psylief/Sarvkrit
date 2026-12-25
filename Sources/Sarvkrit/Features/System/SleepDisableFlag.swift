import AppKit
import Foundation
import os

/// The system-wide `SleepDisabled` flag — the only thing that keeps a Mac awake with the lid shut.
///
/// Unlike a power assertion this is a machine-level setting that survives our process, the user's
/// session, and a reboot. Both setting *and* clearing it need root, so the design spends the one
/// authorisation the user grants on a watchdog that can clean up after we're gone.
enum SleepDisableFlag {
    private static let log = Logger(subsystem: AppIdentity.logSubsystem, category: "KeepAwake")

    /// In the watchdog's command line, so any copy still running can be found and replaced.
    static let watchdogTag = "sarvkrit-sleep-watchdog"

    /// The launchd job the watchdog runs as. One label, so a second activation replaces the first.
    static let jobLabel = "ai.psylief.sarvkrit.sleepwatchdog"

    // MARK: - Reading (no privileges)

    /// What the system currently reports. Nil when `pmset` doesn't list the key at all — which is
    /// not the same as "sleep is enabled".
    static func currentState() -> Bool? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do { try process.run() } catch {
            log.error("could not run pmset: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return KeepAwakeState.parseSleepDisabled(String(decoding: data, as: UTF8.self))
    }

    // MARK: - Writing (one password prompt)

    /// The script run with administrator privileges when the user turns the option on.
    ///
    /// Built as a string so its exact shape is unit-testable — this is a root shell command, and
    /// "looks right" is not good enough.
    ///
    /// **The watchdog is handed to launchd rather than backgrounded.** `do shell script ... with
    /// administrator privileges` kills whatever the script left running when it returns, `nohup`
    /// or not, so the watchdog that used to be started that way never lived to restore anything.
    /// `FanHelperScript` met the same thing and has the same answer: a job in the system domain
    /// belongs to launchd. The plist sits in a root-owned directory under `/var/run`, so a restart
    /// leaves nothing behind.
    ///
    /// The flag is set before the job starts, so a watchdog that finds the app already gone clears
    /// it rather than being overtaken by it. Once the old job is out nothing is guarding the flag,
    /// so every failure from there on puts sleep back.
    static func enableScript(pid: Int32, deadline: Date) -> String {
        let watchdog = watchdogScript(pid: pid, deadline: deadline)
        let plist = FanHelperScript.jobPlist(
            label: jobLabel, arguments: ["/bin/sh", "-c", watchdog])
        return """
        STAGE=
        fail() { /usr/bin/pmset -a disablesleep 0; [ -n "$STAGE" ] && /bin/rm -rf "$STAGE"; exit "$1"; }
        \(removeJob)
        /usr/bin/pmset -a disablesleep 1 || fail 2
        STAGE=$(/usr/bin/mktemp -d /var/run/sarvkrit-sleep.XXXXXXXX) || fail 3
        /usr/sbin/chown root:wheel "$STAGE" || fail 3
        /bin/chmod 0700 "$STAGE" || fail 3
        /bin/cat > "$STAGE/job.plist" <<'PLIST' || fail 4
        \(plist)
        PLIST
        /bin/chmod 0644 "$STAGE/job.plist" || fail 4
        tries=1
        until /bin/launchctl bootstrap system "$STAGE/job.plist"; do
        [ "$tries" -lt 5 ] || fail 5
        tries=$((tries+1))
        /bin/sleep 1
        done
        """
    }

    /// What the job runs: wait for the app to go or the deadline to pass, then restore sleep.
    ///
    /// The deadline is a time on the clock, not a count of naps, because a count falls behind by
    /// however long each check takes.
    static func watchdogScript(pid: Int32, deadline: Date) -> String {
        """
        # \(watchdogTag)
        while kill -0 \(pid) 2>/dev/null && [ "$(/bin/date +%s)" -lt \(Int(deadline.timeIntervalSince1970)) ]; do /bin/sleep \(pollSeconds); done
        /usr/bin/pmset -a disablesleep 0
        """
    }

    /// How often the watchdog looks. `KeepAwakeFeature.expiryRecheckDelay` has to be longer.
    static let pollSeconds = 5

    /// `pmset` comes last so the script's result is whether sleep came back. Booting out a job that
    /// isn't there fails, and that is the ordinary case after the watchdog has done its work.
    static func disableScript() -> String {
        """
        \(removeJob)
        /usr/bin/pmset -a disablesleep 0
        """
    }

    /// Stops the pending watchdog without letting it touch the flag: it has no signal handler, so
    /// it dies where it stands.
    private static let removeJob = """
        /bin/launchctl bootout system/\(jobLabel) 2>/dev/null
        /usr/bin/pkill -f '\(watchdogTag)' 2>/dev/null
        /bin/rm -rf /var/run/sarvkrit-sleep.*
        """

    /// Runs a script as root via the standard macOS authorisation dialog.
    ///
    /// No privileged helper and no cached authorisation: `SMJobBless` needs a Developer ID
    /// certificate this app doesn't have, and a half-installed helper is far nastier to debug than
    /// typing a password.
    @discardableResult
    static func runPrivileged(_ script: String) -> Bool {
        let source = "do shell script \"\(escaped(script))\" with administrator privileges"
        var error: NSDictionary?
        guard let appleScript = NSAppleScript(source: source) else { return false }
        appleScript.executeAndReturnError(&error)

        if let error {
            // -128 is the user cancelling the dialog, which is a normal outcome, not a failure.
            let code = (error[NSAppleScript.errorNumber] as? Int) ?? 0
            if code != -128 {
                log.error("privileged command failed: \(String(describing: error), privacy: .public)")
            }
            return false
        }
        return true
    }

    private static func escaped(_ script: String) -> String {
        script
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
