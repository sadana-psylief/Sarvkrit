import Foundation
import os

/// Lets the update check count this Mac, if its owner is fine with that. See `UsagePing`.
///
/// The permission is a file: while it is there and fresh, `check-for-update.sh` sends its contents
/// along. Refreshing it every hour is how the script knows Sarvkrit has been open lately. launchd
/// runs the script either way, and a Mac where the app is never opened isn't one that uses it.
@MainActor
final class UsageCount: ObservableObject {
    static let shared = UsageCount(
        // Test runs and build folders aren't users.
        isAvailable: !AppIdentity.isRunningTests && UpdateCheckAgent.isInstalledLocation())

    /// False hides the switch and the notice as well: a switch for something that can't happen
    /// would only raise the question.
    let isAvailable: Bool

    private let onByDefault: Bool
    private let defaults: UserDefaults
    private let directory: URL
    private let now: () -> Date
    private var timer: Timer?
    private let log = Logger(subsystem: AppIdentity.logSubsystem, category: "UsageCount")

    static let enabledKey = "usageCount.enabled"
    static let answeredKey = "usageCount.noticeAnswered"
    static let shownKey = "usageCount.noticeShownAt"

    /// Must agree with `check-for-update.sh`; a test pins the two together.
    static let fileName = "usage-count"

    init(isAvailable: Bool,
         onByDefault: Bool = UsagePing.onByDefault,
         defaults: UserDefaults = .standard,
         directory: URL = UpdateFeedStore.defaultDirectory,
         now: @escaping () -> Date = Date.init) {
        self.isAvailable = isAvailable
        self.onByDefault = onByDefault
        self.defaults = defaults
        self.directory = directory
        self.now = now
    }

    /// Using the switch answers the notice too.
    var isOn: Bool {
        get { defaults.object(forKey: Self.enabledKey) as? Bool ?? onByDefault }
        set {
            guard newValue != isOn || needsNotice else { return }
            objectWillChange.send()
            defaults.set(newValue, forKey: Self.enabledKey)
            defaults.set(true, forKey: Self.answeredKey)
            refresh()
        }
    }

    var needsNotice: Bool { isAvailable && !defaults.bool(forKey: Self.answeredKey) }

    /// The first time only. Not announced: nothing on screen depends on it.
    func noticeWasShown() {
        guard needsNotice, defaults.object(forKey: Self.shownKey) == nil else { return }
        defaults.set(now(), forKey: Self.shownKey)
    }

    func start() {
        guard isAvailable, timer == nil else { return }
        let timer = Timer(timeInterval: 60 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 60 * 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    /// Writes the file, or removes it the moment counting isn't allowed.
    func refresh() {
        guard isAvailable else { return }
        let file = directory.appendingPathComponent(Self.fileName)
        let allowed = UsagePing.isAllowed(
            isOn: isOn,
            noticeAnswered: defaults.bool(forKey: Self.answeredKey),
            noticeShownAt: defaults.object(forKey: Self.shownKey) as? Date,
            now: now())
        do {
            if allowed {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let fields = UsagePing.fields(
                    appVersion: Bundle.main.shortVersionString,
                    macOS: UsagePing.macOSVersion(ProcessInfo.processInfo.operatingSystemVersion),
                    chip: UsagePing.chip)
                try Data(fields.utf8).write(to: file, options: .atomic)
            } else if FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.removeItem(at: file)
            }
        } catch {
            log.error("could not update the count file: \(error.localizedDescription, privacy: .public)")
        }
    }
}
