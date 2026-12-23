import Foundation

/// What the daily count says about this Mac, and when it may be sent. Pure, so the promise in the
/// README is a set of tests.
///
/// **The app sends none of this itself.** It goes along with the update check, which is one request
/// either way: `UsageCount` leaves these fields in a file, and `check-for-update.sh` sends them to
/// sarvkrit.com, which answers with the newest version and passes the count to Umami. Umami never
/// hears from this Mac, so it has no address to build a visitor or a city from.
enum UsagePing {

    /// Whether someone who has not chosen is counted. `false` makes this opt-in; the notice and
    /// the switch follow.
    static let onByDefault = true

    /// How long an unanswered notice waits before counting starts.
    static let noticePeriod: TimeInterval = 60 * 60 * 24

    static func isAllowed(isOn: Bool, noticeAnswered: Bool, noticeShownAt: Date?, now: Date) -> Bool {
        guard isOn else { return false }
        if noticeAnswered { return true }
        guard let noticeShownAt else { return false }
        return now.timeIntervalSince(noticeShownAt) >= noticePeriod
    }

    /// Everything that is about this Mac, form-encoded as the script sends it. The script adds one
    /// more, `first_this_month`. A new field belongs in the README, the Settings text, and the
    /// website's `worker/index.ts`, which drops a count it doesn't recognise.
    static func fields(appVersion: String, macOS: String, chip: String) -> String {
        "version=\(appVersion)&macos=\(macOS)&chip=\(chip)"
    }

    /// "27.2", without the patch.
    static func macOSVersion(_ version: OperatingSystemVersion) -> String {
        "\(version.majorVersion).\(version.minorVersion)"
    }

    /// The kind of chip, not the model. Asks the hardware, because a build running under Rosetta
    /// would call itself Intel.
    static var chip: String {
        var isARM: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let found = sysctlbyname("hw.optional.arm64", &isARM, &size, nil, 0) == 0
        return found && isARM == 1 ? "apple-silicon" : "intel"
    }
}
